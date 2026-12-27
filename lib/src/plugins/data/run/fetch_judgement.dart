import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../domain/logs/run_log_event.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../domain/net/plugin_fetch_rules.dart';
import '../../domain/package/host_rules.dart';
import '../../domain/run/plugin_engine.dart';
import '../../domain/run/web_session.dart';
import '../net/plugin_http.dart';
import 'plugin_limiter.dart';
import 'run_cancel.dart';

final _log = Logger('plugin_run');

/// What the host knows about one run, fixed when the run starts: the fetch
/// handler judges every request of the run against this snapshot, so a change
/// of the plugin or its settings mid-run never widens what the script may
/// reach.
class JobContext {
  JobContext({
    required this.installId,
    required this.job,
    required this.cancel,
    required Set<String> manifestHosts,
    this.sessionHost,
    this.sessionAllowed = _never,
  }) : manifestHosts = Set.unmodifiable(manifestHosts);

  final String installId;

  /// The runtime job of this run.
  final int job;

  /// Cancelled when the run is stopped for any reason (caller, plugin change,
  /// deadline): the handler answers every pending and later fetch `abandoned`.
  final RunCancel cancel;

  /// Hosts the manifest declares: they only shape what is reported as
  /// contacted, never what may be reached.
  final Set<String> manifestHosts;

  /// The one host this run may send cookies to; null: none.
  final String? sessionHost;

  /// Whether the user still allows [sessionHost], asked again around the
  /// cookie read: taking the permission back ends a running run's use of it.
  final bool Function() sessionAllowed;

  static bool _never() => false;

  /// Set by the handler when a 429 / 503 answer reached the script: its
  /// `Retry-After` clamped to 1 s .. 15 min, else 60 s.
  Duration? rateLimitSeen;

  /// Set by the handlers when a fetch failed on the secure connection; the
  /// script only sees `network`.
  bool tlsFailed = false;

  /// Strings to hide in the run log: values the handler saw that look like
  /// secrets (authorization headers and the like).
  final Set<String> maskValues = {};

  /// Most values [maskValues] keeps: a script cannot grow it without bound.
  static const maxMaskValues = 256;

  /// Set once a value did not fit in [maskValues]: the log then drops free
  /// text, since it cannot be masked reliably.
  bool maskOverflow = false;

  /// Adds [values] to [maskValues] up to [maxMaskValues].
  void addMask(Iterable<String> values) {
    for (final value in values) {
      if (maskValues.contains(value)) continue;
      if (maskValues.length >= maxMaskValues) {
        maskOverflow = true;
        return;
      }
      maskValues.add(value);
    }
  }

  /// What the log keeps of each request of the run (no query string, header
  /// or body), refused ones included.
  final List<RunLogRequest> requests = [];

  /// Most distinct hosts [contactedHosts] keeps for one run.
  static const maxContactedHosts = 32;

  final List<String> _contactedHosts = [];
  final Set<String> _contactedHostSet = {};

  /// True when more than [maxContactedHosts] distinct hosts were actually sent
  /// requests in this run.
  bool hostsMore = false;

  /// Records [host] as actually contacted (called from the transport right
  /// before request bytes go out). Normalizes to lower-case, ignores empty
  /// values, deduplicates in first-seen order, and caps at [maxContactedHosts].
  void recordContactedHost(String host) {
    final normalized = host.toLowerCase();
    if (normalized.isEmpty || _contactedHostSet.contains(normalized)) return;
    if (_contactedHosts.length >= maxContactedHosts) {
      hostsMore = true;
      return;
    }
    _contactedHostSet.add(normalized);
    _contactedHosts.add(normalized);
  }

  /// Distinct non-empty hosts (or wildcard manifest patterns) of requests
  /// actually sent in this run, in first-seen order.
  List<String> get contactedHosts =>
      _contactedHosts.isEmpty ? const [] : List.unmodifiable(_contactedHosts);
}

/// Most requests one run's record keeps.
const _maxRecordedRequests = 100;

/// The verdict of [judgeFetch].
sealed class FetchJudgement {
  const FetchJudgement();
}

/// The request may be sent now: the spacing slot is taken.
final class AllowedFetch extends FetchJudgement {
  const AllowedFetch({
    required this.method,
    required this.url,
    required this.headers,
    required this.body,
    required this.timeLeft,
    required this.reportedHost,
    this.session = false,
  });

  /// Upper-case `GET` or `POST`.
  final String method;
  final Uri url;

  /// Filtered headers, ready to send.
  final Map<String, String> headers;
  final Uint8List body;

  /// What is left of the request's deadline after the spacing wait.
  final Duration timeLeft;

  /// Host to record as contacted when bytes go out: the `*.base` pattern when
  /// only a wildcard manifest entry matches, else the exact host.
  final String reportedHost;

  /// The request carries the site cookies: an allowed `GET` over `https` to
  /// [JobContext.sessionHost].
  final bool session;
}

/// The request is not sent; [outcome] is the answer the script gets.
final class RefusedFetch extends FetchJudgement {
  const RefusedFetch(this.outcome);

  final EngineFetchOutcome outcome;
}

/// Judges one request in the order: job, cancelled run, URL (plain `http` to a
/// public address is refused later by the transport), method / body / headers,
/// then the plugin's spacing slot. The slot wait counts against the request's
/// deadline and stops when [cancel] (default: the run's token) fires. Credential
/// header values become masks first, so refused requests are covered too.
/// Never throws for a bad request.
Future<FetchJudgement> judgeFetch(
  EngineFetchRequest request,
  JobContext context,
  PluginLimiter limiter, {
  CancelToken? cancel,
}) async {
  final clock = Stopwatch()..start();
  // Credential headers are noted for every request, refused ones too: the
  // script may print them whatever the answer was.
  context.addMask(headerSecretsOf(request.headers));
  final requested = pluginRequestHeaders(request.headers);
  // 1 job
  if (request.installId != context.installId) {
    return const RefusedFetch(EngineFetchOutcome.invalidRequest);
  }
  if (context.cancel.isCancelled) {
    return const RefusedFetch(EngineFetchOutcome.abandoned);
  }
  // 2 URL shape
  final judged = judgeRequestUrl(request.url);
  final url = judged.uri;
  switch (judged.verdict) {
    case PluginUrlVerdict.invalid:
      return const RefusedFetch(EngineFetchOutcome.invalidRequest);
    case PluginUrlVerdict.blocked:
      return const RefusedFetch(EngineFetchOutcome.blockedHost);
    case PluginUrlVerdict.allowed:
      break;
  }
  // 3 method, body, headers
  final method = request.method.toUpperCase();
  if (url == null ||
      requested == null ||
      (method != 'GET' && method != 'POST') ||
      (method == 'GET' && request.body.isNotEmpty)) {
    return const RefusedFetch(EngineFetchOutcome.invalidRequest);
  }
  // The cookies: only the user's site, only a read, never in the clear.
  final session = request.headers.any(
    (h) => h.$1.toLowerCase() == webSessionHeader,
  );
  if (session) {
    final host = context.sessionHost;
    if (host == null) {
      return const RefusedFetch(EngineFetchOutcome.notConsented);
    }
    if (method != 'GET' ||
        url.scheme != 'https' ||
        url.port != 443 ||
        url.host != host) {
      return const RefusedFetch(EngineFetchOutcome.invalidRequest);
    }
  }
  // 4 spacing; the wait counts against the deadline
  final deadline = Duration(milliseconds: request.deadlineMs);
  final granted = await limiter.acquire(
    context.installId,
    timeLeft: deadline - clock.elapsed,
    cancel: cancel ?? context.cancel,
  );
  switch (granted) {
    case LimiterResult.cancelled:
      return const RefusedFetch(EngineFetchOutcome.abandoned);
    case LimiterResult.tooLate:
      _log.info('Plugin fetch not sent: spacing wait exceeds deadline');
      return const RefusedFetch(EngineFetchOutcome.network);
    case LimiterResult.granted:
      break;
  }
  final left = deadline - clock.elapsed;
  if (left <= Duration.zero) {
    return const RefusedFetch(EngineFetchOutcome.network);
  }
  return AllowedFetch(
    method: method,
    url: url,
    headers: requested.headers,
    body: request.body,
    timeLeft: left,
    reportedHost: _reportedHost(url, context.manifestHosts),
    session: session,
  );
}

/// What a request to [url] is reported as: a declared host is itself; a host
/// only a wildcard covers is reported as the `*.base` pattern, since its label
/// may carry a value of the plugin's settings.
String _reportedHost(Uri url, Set<String> manifestHosts) {
  // `a.example.com.` is the same host as `a.example.com`.
  final host = url.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
  if (manifestHosts.contains(host)) return host;
  for (final entry in manifestHosts) {
    final pattern = HostPattern.tryParse(entry);
    if (pattern != null && pattern.isWildcard && pattern.matches(host)) {
      return pattern.entry;
    }
  }
  return host;
}

/// Notes what an answer tells the run: a 429 / 503 sets
/// [JobContext.rateLimitSeen] (the longest wait wins) and every `set-cookie`
/// value becomes a mask. Every status is still an answer for the script.
void noteResponse(JobContext context, PluginHttpResponse response) {
  if (response.status == 429 || response.status == 503) {
    String? retryAfter;
    for (final (name, value) in response.headers) {
      if (name == 'retry-after') {
        retryAfter = value;
        break;
      }
    }
    final wait = parseRetryAfter(retryAfter);
    final seen = context.rateLimitSeen;
    if (seen == null || wait > seen) context.rateLimitSeen = wait;
  }
  for (final (name, value) in response.headers) {
    if (name == 'set-cookie') context.addMask(setCookieSecrets(value));
  }
}

/// Logs a failure nobody expected and gives the outcome the script gets:
/// the outer catch of every fetch path.
EngineFetchOutcome unexpectedFetchFailure(Object error) {
  _log.warning('A plugin fetch failed: ${error.runtimeType}');
  return EngineFetchOutcome.network;
}

/// Notes the request for the run log: method, host, path, [status] (null when
/// no answer came) and [ms]. Refused requests are kept, `blocked` when the
/// outcome is [EngineFetchOutcome.blockedHost]. Stops at 100 requests.
void recordFetch(
  EngineFetchRequest request,
  JobContext context,
  EngineFetchOutcome outcome,
  int? status,
  int ms,
) {
  if (context.requests.length >= _maxRecordedRequests) {
    return;
  }
  final uri = Uri.tryParse(request.url);
  context.requests.add(
    RunLogRequest(
      method: _cut(request.method.toUpperCase(), 16),
      host: _cut(uri?.host ?? '', 253),
      path: uri?.path ?? '',
      status: outcome == EngineFetchOutcome.ok ? status : null,
      ms: ms,
      blocked: outcome == EngineFetchOutcome.blockedHost,
    ),
  );
}

String _cut(String text, int max) =>
    text.length <= max ? text : text.substring(0, max);
