import 'dart:convert';

import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../../test/online/proxy/support/fixture_upstream.dart';

/// Short limits so a step lasts seconds: 1 MiB chunks, a 2 s stall, a 3 s
/// expiry margin and a 100 ms first reconnect wait.
const refreshLimits = ProxyLimits(
  chunkBytes: 1024 * 1024,
  minChunkProgress: 64 * 1024,
  headKeep: Duration(seconds: 5),
  stall: Duration(seconds: 2),
  expiryMargin: Duration(seconds: 3),
  reconnectDelay: Duration(milliseconds: 100),
);

/// One `stream` run the fake plugin answered.
typedef StreamRun = ({String item, bool fresh, int sig, int atMs});

/// What the fake `stream.js` and the fixture do for each item: the link has
/// a `sig` that a fresh run bumps, the fixture refuses an old `sig` after its
/// first [goodRequests] requests, and the first answer may expire soon.
class LinkRules {
  /// The `sig` of the current link of each item (1 until a fresh run).
  final sig = <String, int>{};

  /// Item -> requests of `sig=1` the fixture serves before it answers 403.
  /// The open of a track costs 3 requests (probe, tail, reopen): to cut the
  /// body of a track that plays, set it from the request count after the
  /// track played for a moment.
  final goodRequests = <String, int>{};

  /// Items whose fresh run answers the same link again.
  final refuseFresh = <String>{};

  /// Items whose fresh run fails as a network error (a plugin that cannot
  /// reach its host): the proxy records an offline cut, not a track one.
  final failFresh = <String>{};

  /// Item -> expiry of its first answer, from the run.
  final expiry = <String, Duration>{};
  final runs = <StreamRun>[];

  /// Item -> wall-clock time until which the `sig=1` link stays valid (a real
  /// CDN keeps an unexpired signed link working after a fresh run).
  final firstLinkExpiry = <String, DateTime>{};

  /// `<item> <query>` of every 403 the fixture answered.
  final forbidden = <String>[];
  final clock = Stopwatch()..start();

  RunOutcome answer(String item, bool fresh) {
    if (fresh && !refuseFresh.contains(item)) {
      sig.update(item, (n) => n + 1, ifAbsent: () => 2);
    }
    final n = sig[item] ?? 1;
    runs.add((
      item: item,
      fresh: fresh,
      sig: n,
      atMs: clock.elapsedMilliseconds,
    ));
    if (fresh && failFresh.contains(item)) {
      // A socket failure behind the error: recorded offline, as on a device
      // without a connection (a bare network script error maps to busy).
      return const RunScriptError(
        RunErrorKind.network,
        'host unreachable',
        fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
      );
    }
    final expires = n == 1 ? expiry[item] : null;
    if (expires != null) {
      // Same answer may be issued again; keep the latest declared expiry.
      firstLinkExpiry[item] = DateTime.now().add(expires);
    }
    return RunOk(
      jsonEncode({
        'url': 'https://stream.example.test/$item.mp3?sig=$n',
        'mimeType': 'audio/mpeg',
        if (expires != null)
          'expiresAtMs': DateTime.now().add(expires).millisecondsSinceEpoch,
      }),
    );
  }

  /// `ok` when the fixture serves [r], else null (answers 403).
  String? check(FixtureUpstream main, FixtureRequest r) {
    final item = r.path.substring(1).replaceAll('.mp3', '');
    final good = goodRequests[item];
    final late =
        good != null &&
        main.requests.where((x) => x.path == r.path).length > good;
    final firstExpiry = firstLinkExpiry[item];
    final firstStillValid =
        firstExpiry != null &&
        !late &&
        r.query == 'sig=1' &&
        DateTime.now().isBefore(firstExpiry);
    final ok =
        (r.query == 'sig=${sig[item] ?? 1}' && !(late && r.query == 'sig=1')) ||
        firstStillValid;
    if (!ok) forbidden.add('$item ${r.query}');
    return ok ? 'ok' : null;
  }

  Iterable<StreamRun> freshRunsOf(String item) =>
      runs.where((r) => r.item == item && r.fresh);
}
