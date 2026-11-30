import 'dart:async';

import 'package:logging/logging.dart';

import '../../../playback/data/remote_open_coordinator.dart'
    show OpenClock, SystemOpenClock;
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/net/plugin_http.dart';
import '../run/streaming_run_client.dart';
import 'failure_memory.dart';
import 'install_view.dart';
import 'lock_gate.dart';
import 'open_call.dart';
import 'playthrough.dart';
import 'playthrough_open.dart';
import 'proxy_limits.dart';
import 'proxy_paths.dart';
import 'proxy_refusal.dart';
import 'open_flow.dart';
import 'proxy_token.dart';

final _log = Logger('online.proxy');

/// The registry behind `openOptionsFor`: one [Playthrough] per URL. It shares
/// the resolve, counts the completed calls the engine has not abandoned,
/// checks install, generation and lock again, and records every failure
/// before it answers null. Nothing is evicted: a playthrough ends when its
/// last call is gone, its install is dropped or the registry closes.
class Playthroughs {
  Playthroughs({
    required this.token,
    required this.installs,
    required this.gate,
    required this.runs,
    required this.http,
    required this.memory,
    this.clock = const SystemOpenClock(),
    this.limits = const ProxyLimits(),
    this.onCut = _noCut,
  });

  final ProxyToken token;
  final InstallLookup installs;
  final LockGate gate;
  final StreamingRunClient runs;
  final PluginHttpClient http;
  final FailureMemory memory;
  final OpenClock clock;
  final ProxyLimits limits;
  final void Function(String url, int offset, RemoteFailure failure) onCut;

  final _live = <String, Playthrough>{};
  var _seq = 0;
  var _closed = false;
  static void _noCut(String u, int o, RemoteFailure f) {}
  bool get isClosed => _closed;
  int get count => _live.length;
  int nextSeq() => _seq++; // a new open episode number
  Playthrough? lookup(String url) => _live[url];

  Future<RemoteOpenOptions?> open(Uri uri, Future<void> abandoned) async {
    final call = OpenCall(_seq++, abandoned, clock, limits);
    try {
      return await OpenFlow(this).run(uri, call);
    } finally {
      call.dispose();
    }
  }

  Playthrough begin(String url, ProxyTarget t, InstallView view, OpenCall c) {
    final p = Playthrough(
      url: url,
      installId: t.installId,
      gen: t.gen,
      itemId: t.itemId,
      limits: limits,
      clock: clock,
      onCut: onCut,
      onEnded: (p) {
        if (identical(_live[p.url], p)) _live.remove(p.url);
      },
    );
    p.seq = c.seq;
    _live[url] = p;
    if (_live.length > 16) _log.warning('Many playthroughs');
    unawaited(_work(p, view, c.left));
    return p;
  }

  Future<void> _work(
    Playthrough p,
    InstallView view,
    Duration Function() left,
  ) async {
    OpenOutcome out;
    try {
      out = await openPlaythrough(
        p,
        view,
        runs: runs,
        http: http,
        limits: limits,
        clock: clock,
        left: left,
      );
    } on Object catch (e) {
      _log.warning('The shared open threw (${e.runtimeType})');
      out = OpenFailed(
        plainFailure(RemoteFailureKind.busy, p.installId, view.name),
      );
    }
    if (!p.opened.isCompleted) p.opened.complete(out);
    // A failed open is discarded at once: the next call starts afresh.
    if (out is OpenFailed) p.end();
  }

  /// A call leaves the shared open. The last one cancels the work; a
  /// playthrough nobody counts is ended.
  void leave(Playthrough p, OpenCall call) {
    if (call.waiting) {
      call.waiting = false;
      p.waiters--;
    }
    if (p.waiters == 0 && p.refs == 0) p.end();
  }

  void release(Playthrough p, OpenCall call) {
    if (call.onAbandoned == null) return;
    call.onAbandoned = null;
    p.refs--;
    if (p.refs == 0 && p.waiters == 0) p.end();
  }

  /// Whether the GET or chunk of [url] may be served now. A lock, a drop or
  /// an unknown gate is recorded before it answers no.
  Future<bool> servableNow(String url) async {
    final p = _live[url];
    if (p == null || p.ended || p.refs <= 0) return false;
    final answer = await gate.locked(p.installId);
    if (p.ended) return false;
    final view = installs.view(p.installId);
    if (view == null || view.installedAt != p.gen) {
      fail(url, p.seq, p.installId, ProxyRefusal.sourceRemoved);
      return false;
    }
    final why = gateRefusal(answer);
    if (why != null) {
      fail(url, p.seq, p.installId, why);
      return false;
    }
    return true;
  }

  /// An install was removed or reinstalled: its playthroughs end.
  void dropInstall(String installId) =>
      _endWhere((p) => p.installId == installId, ProxyRefusal.sourceRemoved);

  /// The server died: every playthrough ends, busy; the next open is afresh.
  void endAll() => _endWhere((_) => true, ProxyRefusal.serverDown);

  void _endWhere(bool Function(Playthrough) test, ProxyRefusal why) {
    for (final p in _live.values.where(test).toList()) {
      fail(p.url, p.seq, p.installId, why);
      p.end();
    }
  }

  void close() {
    _closed = true;
    _live.values.toList().forEach((p) => p.end());
  }

  InstallView? view(ProxyTarget t) {
    final view = installs.view(t.installId);
    return view != null && view.installedAt == t.gen ? view : null;
  }

  RemoteOpenOptions? removed(String url, OpenCall call, ProxyTarget t) =>
      fail(url, call.seq, t.installId, ProxyRefusal.sourceRemoved);

  /// Records the failure and returns null.
  RemoteOpenOptions? fail(
    String url,
    int seq,
    String installId,
    ProxyRefusal why,
  ) {
    memory.record(
      url,
      failureOfRefusal(
        why,
        installId: installId,
        sourceName: installs.nameOf(installId) ?? '',
      ),
      seq: seq,
    );
    return null;
  }
}
