import 'dart:async';

import 'package:logging/logging.dart';

import 'open_call.dart';
import 'playthroughs.dart';
import 'proxy_paths.dart';
import 'proxy_refusal.dart';

final _log = Logger('online.proxy');

/// `prepare(uri)`: warms a playthrough (resolve, first chunk, sniff) before
/// the engine asks. It runs non-urgent, is never served alone, records no
/// failure and holds no record. Any URL that is already live (dead included)
/// is left to `OpenFlow`.
class PrepareFlow {
  PrepareFlow(this.r);

  final Playthroughs r;

  Future<void> run(Uri uri) async {
    final ProxyTarget? t = r.isClosed
        ? null
        : matchProxyPath(uri.pathSegments, uri.path, token: r.token.value);
    final url = canonicalProxyUrl(uri.toString());
    if (t == null || url == null || !r.token.matches(uri.pathSegments.first)) {
      return;
    }
    if (r.lookup(url) != null || r.view(t) == null) return;
    final first = await r.gate.locked(t.installId);
    // Everything may have changed during the await.
    if (r.isClosed || r.lookup(url) != null) return;
    final view = r.view(t);
    if (view == null || gateRefusal(first) != null) return;

    // Count only what stays: older resolving prepares are about to end.
    if (r.resolving(t.installId) - r.resolvingPrepares(t.installId) >=
        r.limits.streamRunsPerInstall) {
      _log.info('prepare ${t.installId} capped');
      return;
    }
    r.makeRoomForPrepare(t.installId);
    // Nobody abandons a prepare; the normal deadline bounds the open.
    final call = OpenCall(
      r.nextSeq(),
      Completer<void>().future,
      r.clock,
      r.limits,
    );
    final p = r.begin(url, t, view, call, prepared: true);
    unawaited(p.opened.future.whenComplete(call.dispose));
  }
}
