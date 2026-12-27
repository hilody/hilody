import 'package:logging/logging.dart';

import '../../../foundation/result.dart';
import '../../../platform/domain/web_cookies.dart';
import '../../domain/net/plugin_fetch_rules.dart';
import '../../domain/run/plugin_engine.dart';
import '../net/plugin_http.dart';
import 'fetch_judgement.dart';
import 'plugin_limiter.dart';

export 'fetch_judgement.dart' show JobContext;

/// The script headers a request with cookies keeps: nothing that could act as
/// another caller (`origin`, `authorization`, a method override).
const _sessionHeaders = {'user-agent', 'accept', 'accept-language'};

final _log = Logger('plugin_run');

/// Answers the host `fetch` calls of one run. Never throws: every failure is
/// an answer with the matching outcome.
abstract interface class PluginFetchHandler {
  Future<EngineFetchResponse> handle(
    EngineFetchRequest request,
    JobContext context,
  );
}

/// The one network path of a plugin run: judges each request (job, URL,
/// method and headers; see [judgeFetch]), waits for the plugin's
/// spacing slot, then makes exactly one exchange. Redirects are not followed
/// and 429 / 503 are answers like any other: the script decides what they
/// mean.
class HttpPluginFetchHandler implements PluginFetchHandler {
  HttpPluginFetchHandler({
    required this._http,
    required this._limiter,
    this._cookies,
  });

  final PluginHttpClient _http;
  final PluginLimiter _limiter;

  /// Null where there is no WebView: a request with cookies then has none.
  final WebCookieStore? _cookies;

  @override
  Future<EngineFetchResponse> handle(
    EngineFetchRequest request,
    JobContext context,
  ) async {
    final clock = Stopwatch()..start();
    EngineFetchResponse response;
    try {
      response = await _handle(request, context);
    } on Object catch (error) {
      response = EngineFetchResponse.failure(unexpectedFetchFailure(error));
    }
    recordFetch(
      request,
      context,
      response.outcome,
      response.status,
      clock.elapsedMilliseconds,
    );
    return response;
  }

  Future<EngineFetchResponse> _handle(
    EngineFetchRequest request,
    JobContext context,
  ) async {
    final judged = await judgeFetch(request, context, _limiter);
    switch (judged) {
      case RefusedFetch(:final outcome):
        return EngineFetchResponse.failure(outcome);
      case AllowedFetch():
        break;
    }
    var headers = judged.headers;
    var timeLeft = judged.timeLeft;
    if (judged.session) {
      // The permission may have gone while the run waited.
      if (!context.sessionAllowed()) {
        return EngineFetchResponse.failure(EngineFetchOutcome.notConsented);
      }
      final clock = Stopwatch()..start();
      headers = {
        for (final MapEntry(:key, :value) in headers.entries)
          if (_sessionHeaders.contains(key)) key: value,
      };
      final cookie = await _cookieHeader(judged.url, timeLeft);
      // Again: the read takes time, and the jar may hold another account now.
      if (!context.sessionAllowed()) {
        return EngineFetchResponse.failure(EngineFetchOutcome.notConsented);
      }
      if (cookie != null) {
        headers['cookie'] = cookie;
        // Each cookie on its own: a page may print one of them.
        context.addMask(cookie.split('; ').expand(setCookieSecrets));
      }
      timeLeft -= clock.elapsed;
      if (timeLeft <= Duration.zero) {
        return EngineFetchResponse.failure(EngineFetchOutcome.network);
      }
    }
    // 7 - 9 one exchange
    final answer = await _http.send(
      PluginHttpRequest(
        method: judged.method,
        url: judged.url,
        headers: headers,
        body: judged.body,
      ),
      deadline: timeLeft,
      cancel: context.cancel,
      onSending: () => context.recordContactedHost(judged.reportedHost),
    );
    switch (answer) {
      case Err(:final error):
        if (error == PluginHttpFailure.tls) context.tlsFailed = true;
        return EngineFetchResponse.failure(switch (error) {
          PluginHttpFailure.blockedAddress => EngineFetchOutcome.blockedHost,
          PluginHttpFailure.tooLarge => EngineFetchOutcome.invalidResponse,
          PluginHttpFailure.cancelled => EngineFetchOutcome.abandoned,
          PluginHttpFailure.network ||
          PluginHttpFailure.tls ||
          PluginHttpFailure.unreachable ||
          PluginHttpFailure.timeout ||
          PluginHttpFailure.connectTimeout => EngineFetchOutcome.network,
        });
      case Ok(:final value):
        // 10, 11: every status is an answer; a 429 / 503 is only noted.
        noteResponse(context, value);
        return EngineFetchResponse(
          outcome: EngineFetchOutcome.ok,
          status: value.status,
          // The requested URL: nothing is followed, so it is also the final one.
          url: request.url,
          headers: judged.session
              ? [
                  for (final header in value.headers)
                    if (header.$1 != 'set-cookie') header,
                ]
              : value.headers,
          body: value.body,
          sends: 1,
        );
    }
  }

  /// The cookies the WebView would send to [url], or null: none, too slow or
  /// unreadable.
  Future<String?> _cookieHeader(Uri url, Duration within) async {
    final store = _cookies;
    if (store == null) return null;
    try {
      // A page may set a cookie no header can carry (`é`): that one stays.
      final text = formatCookies([
        for (final c in await readSiteCookies(store, url).timeout(within))
          if (isSendableHeaderValue('${c.name}=${c.value}')) c,
      ]);
      return text.isEmpty ? null : text;
    } on Object catch (e) {
      // The type only: the message could carry a value.
      _log.warning('reading cookies failed: ${e.runtimeType}');
      return null;
    }
  }
}
