import 'package:logging/logging.dart';

import '../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../../../playback/domain/remote_playback.dart';
import 'lock_gate.dart';
import 'open_call.dart';
import 'playthroughs.dart';
import 'plugin_playthrough.dart';
import 'proxy_paths.dart';

final _log = Logger('online.proxy');

/// The steps of one `openOptionsFor` call: check A, join or begin, wait for
/// the shared open, check B. Every failure is recorded before null returns;
/// an abandoned call records nothing.
class OpenFlow {
  OpenFlow(this.r);

  final Playthroughs r;

  Future<RemoteOpenOptions?> run(Uri uri, OpenCall call) async {
    final ProxyTarget? t = r.isClosed
        ? null
        : matchProxyPath(uri.pathSegments, uri.path, token: r.token.value);
    final url = canonicalProxyUrl(uri.toString());
    if (t == null || url == null || !r.token.matches(uri.pathSegments.first)) {
      _log.warning('openOptionsFor got a URL the proxy did not make');
      return null;
    }
    Playthrough? joined;
    try {
      return await _run(t, url, call, (p) => joined = p);
    } on Object catch (e) {
      _log.warning('An open failed (${e.runtimeType})');
      if (!call.abandoned && !r.isClosed) {
        r.fail(url, call.seq, t.installId, ProxyRefusal.gateUnavailable);
      }
      final p = joined;
      if (p != null) r.leave(p, call);
      return null;
    }
  }

  Future<RemoteOpenOptions?> _run(
    ProxyTarget t,
    String url,
    OpenCall call,
    void Function(Playthrough) joinedBy,
  ) async {
    // Check A.
    if (!r.installs.isReady) {
      await Future.any([r.installs.ready, call.goneOrExpired]);
      if (call.abandoned || r.isClosed) return null;
      if (!r.installs.isReady) {
        return r.fail(url, call.seq, t.installId, ProxyRefusal.timeout);
      }
    }
    if (r.view(t) == null) return r.removed(url, call, t);
    final first = await r.gate.locked(t.installId);
    if (call.abandoned || r.isClosed) return null;
    final view = r.view(t);
    if (view == null) return r.removed(url, call, t);
    final refused = gateRefusal(first);
    if (refused != null) return r.fail(url, call.seq, t.installId, refused);

    // Join or begin.
    var p = r.lookup(url);
    // A dead stream (a track-level cut) is replaced by a fresh one.
    if (p != null && p.dead != null) p.end();
    // A prepared stream still opening is ended (nothing recorded) and begun
    // urgent; an opened one is adopted.
    if (p != null && p.prepared && !p.opened.isCompleted && p.waiters == 0) {
      p.end();
    }
    if (p == null || p.ended) p = r.begin(url, t, view, call);
    if (p.prepared) r.memory.hold(url, p);
    p.waiters++;
    call.waiting = true;
    joinedBy(p);

    final outcome = await _outcome(p, call);
    if (outcome == null) {
      if (!call.abandoned) {
        // The shared open did not finish in time (install id and time only).
        _log.info(
          'open deadline passed after ${call.elapsed().inMilliseconds} ms '
          '(${t.installId})',
        );
        r.fail(url, call.seq, t.installId, ProxyRefusal.timeout);
      }
      r.leave(p, call);
      return null;
    }
    if (outcome is OpenFailed) {
      final failure = outcome.failure;
      if (failure != null) {
        r.memory.record(url, failure, seq: call.seq);
        r.failureLog?.note(
          url,
          failure,
          host: p.target?.url.host ?? p.answer?.url.host,
        );
      } else if (!p.cancelledByUs && !call.abandoned && !r.isClosed) {
        // Cancelled by something other than us: never leave "no failure".
        r.fail(url, call.seq, t.installId, ProxyRefusal.gateUnavailable);
      }
      r.leave(p, call);
      return null;
    }

    // Check B: the gate is the last await; the rest is one synchronous block.
    final second = await r.gate.locked(t.installId);
    if (call.abandoned || p.ended) {
      r.leave(p, call);
      return null;
    }
    if (r.view(t) == null) {
      r.leave(p, call);
      return r.removed(url, call, t);
    }
    final locked = gateRefusal(second);
    if (locked != null) {
      r.leave(p, call);
      return r.fail(url, call.seq, t.installId, locked);
    }
    call.waiting = false;
    p.waiters--;
    p.refs++;
    p.prepared = false;
    p.keepTimer?.cancel();
    p.keepTimer = null;
    if (call.seq > p.seq) p.seq = call.seq;
    r.memory.clearBefore(url, call.seq);
    call.onAbandoned = () => r.release(p!, call);
    return RemoteOpenOptions(p.format!);
  }

  Future<OpenOutcome?> _outcome(Playthrough p, OpenCall call) async {
    final first = await Future.any<Object?>([
      p.opened.future,
      call.goneOrExpired,
    ]);
    return first is OpenOutcome ? first : null;
  }
}
