import 'dart:async';
import 'dart:math' as math;

import 'package:logging/logging.dart';

import '../../../playback/data/remote_open_coordinator.dart'
    show OpenClock, SystemOpenClock;
import '../../../playback/data/stream_proxy/failure_memory.dart';
import '../../../playback/data/stream_proxy/network_wake.dart';
import '../../../playback/data/stream_proxy/playthrough.dart' as core;
import '../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../../../playback/data/stream_proxy/proxy_token.dart';
import '../../../playback/data/stream_proxy/stream_hub.dart';
import '../../../playback/data/stream_proxy/upstream_opener.dart'
    show BodyResult, NoUpstreamOpener, UpstreamOpener;
import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../../playback/domain/remote_origin.dart';
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/net/plugin_http.dart';
import '../run/streaming_run_client.dart';
import 'failure_log.dart';
import 'install_view.dart';
import 'lock_gate.dart';
import 'open_call.dart';
import 'open_flow.dart';
import 'playthrough_open.dart';
import 'plugin_playthrough.dart';
import 'plugin_stream_cache.dart';
import 'proxy_paths.dart';
import 'upstream_chunk.dart';

part 'playthrough_checks.dart';
part 'playthrough_fill.dart';

final _log = Logger('online.proxy');

/// The registry behind `openOptionsFor`: one [Playthrough] per URL. It shares
/// the resolve, counts the completed calls the engine has not abandoned,
/// checks install, generation and lock again, and records every failure
/// before it answers null. Nothing is evicted: a playthrough ends when its
/// last call is gone, its install is dropped or the registry closes.
class Playthroughs implements StreamHub {
  @override
  Future<bool> canServe(String url) => servableNow(url);

  @override
  String sourceName(RemoteOrigin origin) =>
      installs.nameOf((origin as PluginOrigin).installId) ?? '';

  @override
  StreamConnection? connectionFor(core.Playthrough playthrough) {
    final p = playthrough as Playthrough;
    final view = installs.view(p.installId);
    final answer = p.answer;
    if (view == null) return null;
    if (answer == null) {
      if (!p.fromStore) return null;
      // A stored song plays to its end without an answer; null would cut it
      // at the next chunk.
      return (
        target: UpstreamTarget(Uri(), const {}),
        opener: NoUpstreamOpener(
          failureOfRefusal(
            ProxyRefusal.badAnswer,
            installId: p.installId,
            sourceName: view.name,
          ),
        ),
      );
    }
    final target = UpstreamTarget(answer.url, answer.headers);
    return (
      target: target,
      opener: PluginUpstreamOpener(
        target,
        view.site,
        http,
        limits,
        clock.now,
        onNoStore: () => p.cacheSession?.forbid(),
      ),
    );
  }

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
    this.failureLog,
    this.wake,
    this.cache,
  });

  /// Null when the caller has none: nothing is stored.
  final PluginStreamCache? cache;

  final ProxyToken token;
  final InstallLookup installs;
  final LockGate gate;
  final StreamingRunClient runs;
  final PluginHttpClient http;
  @override
  final FailureMemory memory;
  @override
  final OpenClock clock;
  @override
  final ProxyLimits limits;
  final void Function(Playthrough p, int offset, RemoteFailure failure) onCut;

  /// Where an open's failure is written to the plugin log; null writes none.
  final ProxyFailureLog? failureLog;

  /// Wakes a waiting reconnect when the network is back; null = never.
  @override
  final NetworkWake? wake;

  final _live = <String, Playthrough>{};
  var _seq = 0;
  var _closed = false;
  static void _noCut(Playthrough p, int o, RemoteFailure f) {}
  bool get isClosed => _closed;
  int get count => _live.length;
  int nextSeq() => _seq++; // a new open episode number
  Playthrough? lookup(String url) => _live[url];

  /// "This song got nothing and cannot reach the network": offline, from
  /// memory, or null. Reads the live playthrough only, never the failure
  /// memory, so an old failure cannot answer for a reopened song.
  RemoteFailure? startLost(String url) {
    final p = _live[url];
    if (p == null || !p.startLost) return null;
    return plainFailure(
      RemoteFailureKind.offline,
      p.installId,
      installs.nameOf(p.installId) ?? '',
      codeUnreachable,
    );
  }

  Future<RemoteOpenOptions?> open(Uri uri, Future<void> abandoned) async {
    final call = OpenCall(_seq++, abandoned, clock, limits);
    try {
      return await OpenFlow(this).run(uri, call);
    } finally {
      call.dispose();
    }
  }

  Playthrough begin(
    String url,
    ProxyTarget t,
    InstallView view,
    OpenCall c, {
    bool prepared = false,
  }) {
    // The engine wants this URL now: a stale prefetch still opening must not
    // keep the install's run lane.
    if (!prepared) {
      endPrepares(t.installId, resolvingOnly: true, exceptUrl: url);
    }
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
    p.prepared = prepared;
    p.reload = cache?.served.begin(url) ?? false;
    _live[url] = p;
    // A prepared playthrough holds nothing until the engine counts it.
    if (!prepared) memory.hold(url, p);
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
        installs: installs,
        http: http,
        limits: limits,
        clock: clock,
        left: left,
        wake: wake,
        attachCache: switch (cache) {
          final cache? => () => cache.attach(
            p,
            view,
            background: _FillOpener(this, p),
          ),
          null => null,
        },
        urgent: !p.prepared,
        beforeUrgent: () =>
            endPrepares(p.installId, resolvingOnly: true, exceptUrl: p.url),
      );
    } on Object catch (e) {
      _log.warning('The shared open threw (${e.runtimeType})');
      out = OpenFailed(
        plainFailure(RemoteFailureKind.busy, p.installId, view.name),
      );
    }
    if (out is OpenDone && p.prepared && !p.ended) {
      p.keepTimer = clock.timer(limits.prepareKeep, () {
        if (p.prepareOnly) p.end();
      });
    }
    if (!p.opened.isCompleted) p.opened.complete(out);
    // A failed open is discarded at once: the next call starts afresh.
    if (out is OpenFailed) {
      p.end();
      _settle(p);
    }
  }

  /// A call leaves the shared open. The last one cancels the work; a
  /// playthrough nobody counts is ended.
  void leave(Playthrough p, OpenCall call) {
    if (call.waiting) {
      call.waiting = false;
      p.waiters--;
    }
    if (p.waiters == 0 && p.refs == 0) p.end();
    _settle(p);
  }

  void release(Playthrough p, OpenCall call) {
    if (call.onAbandoned == null) return;
    call.onAbandoned = null;
    p.refs--;
    if (p.refs == 0 && p.waiters == 0) p.end();
    _settle(p);
  }

  /// The one place a hold on a failure record is released: nobody counts
  /// [p] any more (every call left or was abandoned by the engine), so the
  /// record starts its normal lifetime. A drop or a dead server never gets
  /// here by itself while the engine still counts the URL. [force] is the
  /// registry closing.
  void _settle(Playthrough p, {bool force = false}) {
    if (force || (p.refs <= 0 && p.waiters <= 0)) memory.release(p.url, p);
  }

  void close() {
    _closed = true;
    for (final p in _live.values.toList()) {
      p.end();
      _settle(p, force: true);
    }
  }
}
