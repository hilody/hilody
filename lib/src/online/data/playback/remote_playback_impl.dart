import 'dart:async';
import 'dart:io';

import 'package:logging/logging.dart';

import '../../../playback/data/remote_open_coordinator.dart'
    show OpenClock, SystemOpenClock;
import '../../../playback/domain/playable.dart';
import '../../../playback/domain/remote_origin.dart';
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/net/plugin_http.dart';
import '../../../platform/domain/network_cost.dart';
import '../../../plugins/data/store/plugin_rows.dart';
import '../../domain/contract/item_ref.dart';
import '../proxy/failure_log.dart';
import '../../../playback/data/stream_proxy/failure_memory.dart';
import '../proxy/install_watcher.dart';
import '../proxy/lock_gate.dart';
import '../../../playback/data/stream_proxy/loopback_listener.dart';
import '../../../playback/data/stream_proxy/network_wake.dart';
import '../proxy/playthroughs.dart';
import '../proxy/plugin_stream_cache.dart';
import '../proxy/prepare_flow.dart';
import '../proxy/proxy_handler.dart';
import '../../../playback/data/stream_proxy/proxy_routes.dart';
import '../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../playback/data/stream_proxy/proxy_refusal.dart'
    show plainFailure;
import '../proxy/proxy_paths.dart';
import '../../../playback/data/stream_proxy/proxy_token.dart';
import '../run/streaming_run_client.dart';
import 'remote_playback_ready.dart';

final _log = Logger('online.proxy');

/// `RemotePlayback` of the online module: plugin streams play through the
/// loopback proxy. Built once per app run; the constructor starts the server
/// and the install watcher (its only start-up I/O).
class OnlineRemotePlayback implements RemotePlayback {
  OnlineRemotePlayback({
    required PluginRows rows,
    required StreamingRunClient runs,
    required PluginHttpClient http,
    required Future<Set<String>> Function() lockedIds,
    this.limits = const ProxyLimits(),
    this.clock = const SystemOpenClock(),
    this.cache,
    NetworkCost? networkCost,
    BindServer? bind,
  }) {
    gate = LockGate(lockedIds, clock: clock, limits: limits);
    memory = FailureMemory(clock: clock, limits: limits);
    watcher = InstallWatcher(
      rows,
      onDrop: (id) {
        playthroughs.dropInstall(id);
        unawaited(_sweep());
      },
    );
    final failureLog = ProxyFailureLog.forRuns(runs, clock);
    wake = networkCost == null ? null : NetworkWake(networkCost);
    playthroughs = Playthroughs(
      token: token,
      installs: watcher,
      gate: gate,
      runs: runs,
      http: http,
      memory: memory,
      clock: clock,
      limits: limits,
      failureLog: failureLog,
      wake: wake,
      cache: cache,
      // A stored file that cannot be read says nothing about the plugin.
      onCut: (p, offset, failure) {
        if (p.cacheSession?.broken != true) {
          failureLog.noteCut(p, offset, failure);
        }
      },
    );
    final handler = ProxyHandler(
      hub: playthroughs,
      token: token,
      port: () => listener.port,
    );
    routes.register('source-plugin', handler.call);
    listener = LoopbackListener(
      token: token,
      limits: limits,
      handler: routes.call,
      onDown: playthroughs.endAll,
      bind: bind ?? (address, port) => HttpServer.bind(address, port),
    );
    _bind();
    unawaited(_sweep());
  }

  /// Deletes the stored songs of plugins that are not installed now.
  Future<void> _sweep() async {
    final cache = this.cache;
    if (cache == null) return;
    await Future.wait([cache.store.ready, watcher.ready]);
    // A watcher closed before its first snapshot is ready with no list.
    if (_closed || !watcher.isReady) return;
    await cache.sweep(watcher.views);
  }

  final ProxyLimits limits;
  final OpenClock clock;

  /// The stream cache; null when the caller has none.
  final PluginStreamCache? cache;
  final token = ProxyToken();
  final routes = ProxyRoutes();
  late final LockGate gate;
  late final FailureMemory memory;
  late final InstallWatcher watcher;
  late final Playthroughs playthroughs;

  /// The one subscription to the network level; this class closes it. Null
  /// when no network source was given: reconnects then only follow the clock.
  late final NetworkWake? wake;
  late final LoopbackListener listener;
  var _closed = false;

  /// Starts the server when down; a failed bind is logged (type only).
  void _bind() {
    if (_closed || listener.isUp) return;
    listener.start().then(
      (_) {},
      onError: (Object e) => _log.warning('bind failed (${e.runtimeType})'),
    );
  }

  Future<bool> _ready() => waitUntilReady(
    watcher: watcher,
    listener: listener,
    clock: clock,
    limits: limits,
    bind: _bind,
  );

  /// In-memory lookup: runs no script and registers no URL; only for a song
  /// stored whole is the plugin's config read. May wait up to `readyWait` for
  /// the first rows snapshot and bind (the URL carries the install's generation
  /// and a port).
  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async {
    const remote = Unplayable(UnplayableReason.remote);
    final origin = ref.origin;
    if (origin is! PluginOrigin) return remote;
    final locator = ref.locator;
    if (locator.isEmpty ||
        locator == '.' ||
        locator == '..' ||
        decodeItemId(encodeItemId(locator)) != locator) {
      return remote;
    }
    // Started first, so all waits for the store share one budget.
    final started = clock.now();
    final scanned = cache?.store.scanned(clock.timer, limits.readyWait);
    if (!await _ready() || _closed) return remote;
    final view = watcher.view(origin.installId);
    if (view == null || ref.account != view.account) {
      return const Unplayable(UnplayableReason.sourceRemoved);
    }
    if (gate.recent(origin.installId) == GateAnswer.locked) {
      return const Unplayable(UnplayableReason.proLocked);
    }
    await scanned;
    return RemoteStream(
      Uri.parse(
        buildProxyUrl(
          listener.port!,
          token.value,
          origin.installId,
          view.installedAt,
          locator,
        ),
      ),
      ref.durationMs,
      origin: origin,
      sourceName: view.name,
      cached:
          await cache?.storedWhole(
            view,
            locator,
            clock.timer,
            limits.readyWait - clock.now().difference(started),
          ) ??
          false,
    );
  }

  /// Binds again when down; still down: records busy and answers null.
  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) async {
    if (!listener.isUp && !_closed) {
      try {
        await listener.start();
      } on Object catch (e) {
        _log.warning('bind failed (${e.runtimeType})');
      }
      if (!listener.isUp && !_closed) {
        _recordDown(uri);
        return null;
      }
    }
    return playthroughs.open(uri, abandoned);
  }

  void _recordDown(Uri uri) {
    final key = canonicalProxyUrl(uri.toString());
    final segments = uri.pathSegments;
    if (key == null || segments.length != 5) return;
    final id = segments[2];
    memory.record(
      key,
      plainFailure(RemoteFailureKind.busy, id, watcher.nameOf(id) ?? ''),
      seq: playthroughs.nextSeq(),
    );
  }

  @override
  Future<RemoteFailure?> failureOf(Uri uri) async {
    final key = canonicalProxyUrl(uri.toString());
    return key == null ? null : memory.of(key);
  }

  @override
  RemoteFailure? startLost(Uri uri) {
    final key = canonicalProxyUrl(uri.toString());
    return key == null ? null : playthroughs.startLost(key);
  }

  /// Warms [uri] without serving it; the engine's open adopts it.
  @override
  void prepare(Uri uri) {
    if (_closed || !listener.isUp) return;
    PrepareFlow(playthroughs)
        .run(uri)
        .catchError(
          (Object e) => _log.warning('prepare failed (${e.runtimeType})'),
        );
  }

  @override
  bool dropCached(Uri uri) {
    final url = canonicalProxyUrl(uri.toString());
    final cache = this.cache;
    if (url == null || cache == null) return false;
    final dropped = cache.served.drop(
      url,
      unexplained: () => memory.of(url) == null,
      allowed: () {
        final target = matchProxyPath(
          uri.pathSegments,
          uri.path,
          token: token.value,
        );
        return target != null && playthroughs.view(target) != null;
      },
    );
    // The reload must not join the playback that failed.
    if (dropped) playthroughs.lookup(url)?.end();
    return dropped;
  }

  /// Ends the watcher, every playthrough, the server and the gate's timer.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    playthroughs.close();
    wake?.close();
    gate.close();
    await watcher.close();
    await listener.close();
  }
}
