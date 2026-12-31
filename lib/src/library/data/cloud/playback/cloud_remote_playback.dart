import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hilody_source_api/hilody_source_api.dart'
    show CancelToken, KeepPolicyProvider, SourcePriority, StorageProvider;
import 'package:logging/logging.dart';

import '../../../../database/database.dart';
import '../../../../foundation/result.dart';
import '../../../../platform/domain/network_cost.dart';
import '../../../../playback/data/remote_open_coordinator.dart'
    show OpenClock, SystemOpenClock;
import '../../../../playback/data/stream_cache/cache_session.dart';
import '../../../../playback/data/stream_cache/stream_entry_file.dart';
import '../../../../playback/data/stream_cache/stream_store.dart';
import '../../../../playback/data/stream_proxy/cached_opener.dart';
import '../../../../playback/data/stream_proxy/failure_memory.dart';
import '../../../../playback/data/stream_proxy/loopback_listener.dart';
import '../../../../playback/data/stream_proxy/media_sniff.dart';
import '../../../../playback/data/stream_proxy/network_wake.dart';
import '../../../../playback/data/stream_proxy/playthrough.dart';
import '../../../../playback/data/stream_proxy/playthrough_sniff.dart';
import '../../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../../../../playback/data/stream_proxy/proxy_routes.dart';
import '../../../../playback/data/stream_proxy/proxy_token.dart';
import '../../../../playback/data/stream_proxy/stream_hub.dart';
import '../../../../playback/data/stream_proxy/upstream_opener.dart';
import '../../../../playback/domain/playable.dart';
import '../../../../playback/domain/playback_notice.dart';
import '../../../../playback/domain/remote_origin.dart';
import '../../../../playback/domain/remote_playback.dart';
import '../cloud_connections.dart';
import 'cloud_account_sessions.dart';
import 'cloud_proxy_paths.dart';
import 'cloud_route_handler.dart';
import 'cloud_upstream_opener.dart';

final _log = Logger('cloud.proxy');

/// Single-query database lookup for cloud playback routing.
typedef CloudTrackRecord = ({
  String uid,
  String locator,
  String? revision,
  int? sizeBytes,
  String status,
  String? scanError,
});

class _CloudPlaythrough extends Playthrough {
  _CloudPlaythrough({
    required super.url,
    required CloudOrigin super.origin,
    required this.sourceName,
    required this.trackId,
    required super.limits,
    required super.clock,
    required super.onCut,
    required super.onEnded,
  }) : super(gen: 1, itemId: '$trackId');

  final String sourceName;
  final int trackId;
  String? locator;
  int? knownSize;

  /// Served from the complete stored copy of the song.
  bool fromStore = false;

  /// Opened again because the stored copy failed.
  bool reload = false;
  CloudOrigin get cloudOrigin => origin as CloudOrigin;

  /// The providers this stream reads from, borrowed until it ends.
  final held = <StorageProvider, void Function()>{};

  void hold(StorageProvider provider, CloudBorrow borrow) {
    if (!ended) held.putIfAbsent(provider, () => borrow(provider));
  }
}

class _OpenCall {
  _OpenCall(this.seq, Future<void> abandoned, this._clock, ProxyLimits limits)
    : _endsAt = _clock.now().add(limits.openDeadline) {
    _timer = _clock.timer(limits.openDeadline, () {
      expired = true;
      _expired.complete();
    });
    abandoned.then((_) => _abandon(), onError: (Object _) => _abandon());
  }

  final int seq;
  final OpenClock _clock;
  final DateTime _endsAt;
  late final Timer _timer;
  final _gone = Completer<void>();
  final _expired = Completer<void>();

  bool abandoned = false;
  bool expired = false;
  bool waiting = false;
  void Function()? onAbandoned;

  Duration left() => _endsAt.difference(_clock.now());
  Future<void> get goneOrExpired => Future.any([_gone.future, _expired.future]);

  void _abandon() {
    if (abandoned) return;
    abandoned = true;
    _gone.complete();
    onAbandoned?.call();
  }

  void dispose() => _timer.cancel();
}

/// [RemotePlayback] for every registered cloud source through the shared
/// loopback stream proxy core.
class CloudRemotePlayback implements RemotePlayback, CloudRouteHub {
  CloudRemotePlayback({
    required this.db,
    required this.sessions,
    this.onReachable,
    this.store,
    this.limits = const ProxyLimits(),
    this.clock = const SystemOpenClock(),
    NetworkCost? networkCost,
    BindServer? bind,
    this.ownSessions = false,
  }) : _networkCost = networkCost {
    memory = FailureMemory(clock: clock, limits: limits);
    wake = networkCost == null ? null : NetworkWake(networkCost);
    handler = CloudRouteHandler(
      hub: this,
      token: token,
      port: () => listener.port,
    );
    routes.register(cloudProxyRoute, handler.call);
    listener = LoopbackListener(
      token: token,
      limits: limits,
      handler: routes.call,
      onDown: _endAll,
      bind: bind ?? (address, port) => HttpServer.bind(address, port),
    );
    _unlistenDrops = sessions.addDropListener(_dropAccount);
    _bind();
    if (store case final store?) unawaited(_clearStale(store));
  }

  /// Deletes what was stored for an account removed, or moved to another user,
  /// while nothing here was running.
  Future<void> _clearStale(StreamStore store) async {
    await Future.wait([store.ready, sessions.ready]);
    final live = sessions.liveUids;
    if (_closed || live == null) return;
    await store.sweepGroups(StreamRoute.cloud, live);
    for (final uid in live) {
      await _claim(store, uid);
    }
  }

  /// Deletes the songs of the account [uid] when it is gone, or when they were
  /// stored for another user. A new password keeps them.
  Future<void> _claim(StreamStore store, String uid) async {
    // Closed sessions know no owner, which says nothing about the account.
    if (_closed || sessions.liveUids == null) return;
    final owner = sessions.ownerOf(uid);
    if (owner == null) {
      await store.deleteGroup(StreamRoute.cloud, uid);
    } else {
      await store.claimGroup(StreamRoute.cloud, uid, owner);
    }
  }

  final AppDatabase db;
  final CloudAccountSessions sessions;
  final void Function(String uid)? onReachable;

  /// The stream cache; null when the caller has none.
  final StreamStore? store;
  final NetworkCost? _networkCost;
  final bool ownSessions;

  @override
  final ProxyLimits limits;
  @override
  final OpenClock clock;
  final token = ProxyToken();
  final routes = ProxyRoutes();
  @override
  late final FailureMemory memory;
  @override
  late final NetworkWake? wake;
  late final CloudRouteHandler handler;
  late final LoopbackListener listener;
  late final void Function() _unlistenDrops;

  final _live = <String, _CloudPlaythrough>{};

  /// The store state of the latest URLs that had one, oldest first: a
  /// playback may be over when the player asks about it.
  final _served = <String, CacheSession>{};
  static const _servedCap = 16;

  /// Dropped URLs not opened again yet: that playback is not asked about.
  final _reloading = <String>{};
  var _seq = 0;
  var _closed = false;

  int get openPlaythroughs => _live.length;

  void _bind() {
    if (_closed || listener.isUp) return;
    listener.start().then(
      (_) {},
      onError: (Object e) =>
          _log.warning('cloud bind failed (${e.runtimeType})'),
    );
  }

  bool _isOffline() => _networkCost?.current == NetworkCostLevel.offline;

  Future<bool> _waitReady() async {
    if (_closed) return false;
    _bind();
    if (sessions.isReady && listener.isUp) return true;
    final deadline = Completer<bool>();
    final timer = clock.timer(limits.readyWait, () {
      if (!deadline.isCompleted) deadline.complete(false);
    });
    try {
      return await Future.any([
        Future.wait([sessions.ready, listener.ready]).then((_) => true),
        deadline.future,
      ]);
    } finally {
      timer.cancel();
    }
  }

  Future<int?> _trackIdByLocator(int sourceId, String locator) async {
    final row = await db
        .customSelect(
          'SELECT id FROM tracks WHERE source_id = ? AND locator = ?',
          variables: [Variable.withInt(sourceId), Variable.withString(locator)],
        )
        .getSingleOrNull();
    return row?.read<int>('id');
  }

  Future<CloudTrackRecord?> _trackById(String uid, int trackId) async {
    final row = await db
        .customSelect(
          'SELECT t.uid, t.locator, t.revision, t.size_bytes, t.status, '
          't.scan_error '
          'FROM tracks t JOIN sources s ON s.id = t.source_id '
          'WHERE t.id = ? AND s.uid = ? AND s.deleted_at IS NULL',
          variables: [Variable.withInt(trackId), Variable.withString(uid)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    return (
      uid: row.read<String>('uid'),
      locator: row.read<String>('locator'),
      revision: row.readNullable<String>('revision'),
      sizeBytes: row.readNullable<int>('size_bytes'),
      status: row.read<String>('status'),
      scanError: row.readNullable<String>('scan_error'),
    );
  }

  @visibleForTesting
  Future<void> markCloudGoneForTest(String uid, int trackId, String locator) =>
      _markCloudGone(uid, trackId, locator);

  Future<void> _markCloudGone(String uid, int trackId, String locator) async {
    if (_closed || sessions.traitsOf(uid)?.refreshesSongs != true) return;
    try {
      await db.customUpdate(
        "UPDATE tracks SET scan_error = 'cloud_gone', updated_at = ? "
        'WHERE id = ? AND locator = ? '
        "AND status IN ('${TrackStatus.present}', '${TrackStatus.remote}') "
        "AND (scan_error IS NULL OR scan_error != 'cloud_gone') "
        'AND EXISTS (SELECT 1 FROM sources '
        'WHERE id = tracks.source_id AND uid = ? '
        'AND deleted_at IS NULL)',
        variables: [
          Variable.withInt(clock.now().millisecondsSinceEpoch),
          Variable.withInt(trackId),
          Variable.withString(locator),
          Variable.withString(uid),
        ],
        updates: {db.tracks},
      );
    } on Object catch (e) {
      _log.fine('mark cloud_gone failed (${e.runtimeType})');
    }
  }

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async {
    const unplayable = Unplayable(UnplayableReason.remote);
    final origin = ref.origin;
    if (origin is! CloudOrigin) return unplayable;
    if (!await _waitReady() || _closed) return unplayable;
    final account = sessions.live(origin.sourceUid);
    if (account == null || account.needsLogin) return unplayable;
    final port = listener.port;
    if (port == null) return unplayable;
    final trackId =
        ref.trackId ?? await _trackIdByLocator(ref.sourceId, ref.locator);
    if (trackId == null) return unplayable;
    return RemoteStream(
      buildCloudProxyUrl(port, token.value, origin.sourceUid, trackId),
      ref.durationMs,
      origin: CloudOrigin(origin.sourceUid, kind: account.kind),
      sourceName: account.name,
    );
  }

  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) async {
    if (_closed) return null;
    if (!listener.isUp) {
      try {
        await listener.start();
      } on Object catch (e) {
        _log.warning('cloud bind failed (${e.runtimeType})');
      }
      if (!listener.isUp) {
        _recordDown(uri);
        return null;
      }
    }
    final call = _OpenCall(_seq++, abandoned, clock, limits);
    try {
      return await _open(uri, call);
    } finally {
      call.dispose();
    }
  }

  void _recordDown(Uri uri) {
    final key = canonicalCloudProxyUrl(uri);
    final target = matchCloudProxyPath(
      uri.pathSegments,
      uri.path,
      token: token.value,
    );
    if (key == null || target == null) return;
    final account = sessions.live(target.uid);
    memory.record(
      key,
      RemoteFailure(
        RemoteFailureKind.busy,
        origin: CloudOrigin(target.uid, kind: account?.kind),
        sourceName: account?.name ?? '',
      ),
      seq: _seq++,
    );
  }

  Future<RemoteOpenOptions?> _open(Uri uri, _OpenCall call) async {
    final target = matchCloudProxyPath(
      uri.pathSegments,
      uri.path,
      token: token.value,
    );
    final url = canonicalCloudProxyUrl(uri);
    if (target == null ||
        url == null ||
        !token.matches(uri.pathSegments.first)) {
      _log.warning('cloud openOptionsFor got a URL the proxy did not make');
      return null;
    }
    final boundPort = listener.port;
    if (boundPort == null || uri.port != boundPort) {
      final account = sessions.live(target.uid);
      _recordRefusal(
        url,
        call.seq,
        target.uid,
        account?.kind,
        account?.name ?? '',
        ProxyRefusal.serverDown,
      );
      return null;
    }
    if (!sessions.isReady) {
      await Future.any([sessions.ready, call.goneOrExpired]);
      if (call.abandoned || _closed) return null;
      if (!sessions.isReady) {
        _recordRefusal(
          url,
          call.seq,
          target.uid,
          null,
          '',
          ProxyRefusal.timeout,
        );
        return null;
      }
    }
    final account = sessions.live(target.uid);
    if (account == null) {
      _recordRefusal(
        url,
        call.seq,
        target.uid,
        null,
        '',
        ProxyRefusal.sourceRemoved,
      );
      return null;
    }
    if (account.needsLogin) {
      memory.record(
        url,
        RemoteFailure(
          RemoteFailureKind.authRequired,
          origin: CloudOrigin(target.uid, kind: account.kind),
          sourceName: account.name,
        ),
        seq: call.seq,
      );
      return null;
    }

    var p = _live[url];
    if (p != null && p.dead != null) p.end();
    if (p == null || p.ended) {
      p = _begin(url, target, account, call);
    }
    if (p.prepared) {
      memory.clearBefore(url, call.seq);
      memory.hold(url, p);
    }
    p.waiters++;
    call.waiting = true;

    final first = await Future.any<Object?>([
      p.opened.future,
      call.goneOrExpired,
    ]);
    final outcome = first is OpenOutcome ? first : null;
    if (outcome == null) {
      if (!call.abandoned) {
        _recordRefusal(
          url,
          call.seq,
          target.uid,
          account.kind,
          account.name,
          ProxyRefusal.timeout,
        );
      }
      _leave(p, call);
      return null;
    }
    if (outcome is OpenFailed) {
      final failure = outcome.failure;
      if (failure != null) {
        memory.record(url, failure, seq: call.seq);
      } else if (!p.cancelledByUs && !call.abandoned && !_closed) {
        _recordRefusal(
          url,
          call.seq,
          target.uid,
          account.kind,
          account.name,
          ProxyRefusal.badAnswer,
        );
      }
      _leave(p, call);
      return null;
    }
    if (call.abandoned || p.ended) {
      _leave(p, call);
      return null;
    }
    final stillLive = sessions.live(target.uid);
    if (stillLive == null) {
      _leave(p, call);
      _recordRefusal(
        url,
        call.seq,
        target.uid,
        account.kind,
        account.name,
        ProxyRefusal.sourceRemoved,
      );
      return null;
    }
    if (stillLive.needsLogin) {
      _leave(p, call);
      memory.record(
        url,
        RemoteFailure(
          RemoteFailureKind.authRequired,
          origin: CloudOrigin(target.uid, kind: stillLive.kind),
          sourceName: stillLive.name,
        ),
        seq: call.seq,
      );
      return null;
    }

    call.waiting = false;
    p.waiters--;
    p.refs++;
    p.prepared = false;
    p.keepTimer?.cancel();
    p.keepTimer = null;
    if (call.seq > p.seq) p.seq = call.seq;
    memory.clearBefore(url, call.seq);
    final opened = p;
    call.onAbandoned = () => _release(opened, call);
    return RemoteOpenOptions(opened.format!);
  }

  _CloudPlaythrough _begin(
    String url,
    CloudProxyTarget target,
    CloudLiveAccount account,
    _OpenCall call, {
    bool prepared = false,
  }) {
    final p = _CloudPlaythrough(
      url: url,
      origin: CloudOrigin(target.uid, kind: account.kind),
      sourceName: account.name,
      trackId: target.trackId,
      limits: limits,
      clock: clock,
      onCut: (playthrough, _, failure) {
        // Retire a stream that never received upstream bytes so client retries
        // fail promptly with 404 instead of starting another silence budget,
        // and startLost can surface a non-track failure if the player stays
        // waiting on an unopened track.
        if (!playthrough.fed) {
          playthrough.dead ??= failure;
        }
      },
      onEnded: (ended) {
        for (final end in (ended as _CloudPlaythrough).held.values) {
          end();
        }
        if (identical(_live[ended.url], ended)) _live.remove(ended.url);
      },
    );
    p.seq = call.seq;
    p.prepared = prepared;
    p.reload = _reloading.remove(url);
    _served.remove(url);
    _live[url] = p;
    if (!prepared) {
      memory.clearBefore(url, call.seq);
      memory.hold(url, p);
    }
    unawaited(_work(p, account, call.left));
    return p;
  }

  Future<void> _work(
    _CloudPlaythrough p,
    CloudLiveAccount account,
    Duration Function() left,
  ) async {
    OpenOutcome out;
    try {
      out = await _openAndSniff(p, account, left);
    } on Object catch (e) {
      _log.warning('cloud open threw (${e.runtimeType})');
      out = OpenFailed(
        RemoteFailure(
          RemoteFailureKind.busy,
          origin: p.cloudOrigin,
          sourceName: account.name,
        ),
      );
    }
    if (out is OpenDone && p.prepared && !p.ended) {
      p.keepTimer = clock.timer(limits.prepareKeep, () {
        if (p.prepareOnly) p.end();
      });
    }
    if (!p.opened.isCompleted) p.opened.complete(out);
    if (out is OpenFailed) {
      p.end();
      _settle(p);
    }
  }

  Future<OpenOutcome> _openAndSniff(
    _CloudPlaythrough p,
    CloudLiveAccount account,
    Duration Function() left,
  ) async {
    OpenFailed refused(ProxyRefusal why) => OpenFailed(
      failureOfRefusal(why, origin: p.cloudOrigin, sourceName: account.name),
    );
    if (p.token.isCancelled) return const OpenFailed(null);
    final record = await _trackById(account.uid, p.trackId);
    if (p.token.isCancelled) return const OpenFailed(null);
    if (record == null ||
        record.scanError == 'cloud_gone' ||
        (record.status != TrackStatus.present &&
            record.status != TrackStatus.remote)) {
      return OpenFailed(
        RemoteFailure(
          RemoteFailureKind.track,
          origin: p.cloudOrigin,
          sourceName: account.name,
          cause: RemoteFailureCause.gone,
          code: 'gone',
        ),
      );
    }
    p.locator = record.locator;
    p.knownSize = record.sizeBytes;
    final StorageProvider provider;
    switch (sessions.providerFor(account.uid)) {
      case Ok(:final value):
        provider = value;
      case Err(:final error):
        final current = sessions.live(account.uid);
        if (current == null) return refused(ProxyRefusal.sourceRemoved);
        return switch (error) {
          // The player asks the resolver again, which knows the reason.
          CloudProviderFailure.removed || CloudProviderFailure.notRegistered =>
            refused(ProxyRefusal.sourceRemoved),
          // A mistake in the source: only this song fails.
          CloudProviderFailure.misconfigured => refused(ProxyRefusal.badAnswer),
          CloudProviderFailure.notReady ||
          CloudProviderFailure.needsLogin ||
          CloudProviderFailure.failed => OpenFailed(
            RemoteFailure(
              RemoteFailureKind.authRequired,
              origin: p.cloudOrigin,
              sourceName: current.name,
            ),
          ),
        };
    }
    p.hold(provider, sessions.borrow);
    var trackGone = false;
    final opener = _opener(
      p,
      provider,
      record.locator,
      account.name,
      onTrackGone: () => trackGone = true,
    );
    final cache = store == null
        ? null
        : await _cacheFor(
            p,
            account.uid,
            record,
            background: _background(p, provider, record.locator, account.name),
            mayKeep: switch (provider) {
              final KeepPolicyProvider policy => () => _mayKeep(
                provider,
                policy,
                record.locator,
              ),
              _ => null,
            },
          );
    if (p.token.isCancelled) return const OpenFailed(null);
    // Once per stored copy: a reload that fails too takes the usual path.
    if (cache != null && !p.reload) {
      _served[p.url] = cache;
      if (_served.length > _servedCap) _served.remove(_served.keys.first);
    }
    var storedBefore = 0;
    UpstreamOpener upstream = opener;
    if (cache != null) {
      final stored = await openStored(
        p,
        account.name,
        limits,
        left,
        allowed: cloudSniffFormats,
      );
      if (stored != null) {
        if (stored is OpenDone) {
          p.fromStore = true;
          p.answerGen = 1;
          if (cache.mayKeep != null && !_isOffline()) {
            unawaited(_dropIfRefused(cache));
          }
          _logOpened(record.uid, 'from the store, ${p.total} bytes');
        }
        return stored;
      }
      storedBefore = cache.store.lookup(cache.key)?.ranges.length ?? 0;
      upstream = CachedOpener(
        cache,
        opener,
        failureOfRefusal(
          ProxyRefusal.badAnswer,
          origin: p.cloudOrigin,
          sourceName: account.name,
        ),
      );
    }
    // One read of the start from upstream, and whether it came from the copy.
    Future<(OpenOutcome, bool)> fetch() async {
      final chunk = await upstream.open(
        UpstreamTarget(Uri(), const {}),
        0,
        limits.chunkBytes - 1,
        cancel: p.token,
        deadline: left(),
      );
      if (trackGone) {
        await _markCloudGone(account.uid, p.trackId, record.locator);
      }
      final ChunkOpen open;
      switch (chunk) {
        case Err(:final error):
          return (OpenFailed(p.token.isCancelled ? null : error), false);
        case Ok(value: ChunkPastEnd()):
          return (refused(ProxyRefusal.badAnswer), false);
        case Ok(:final value):
          open = value as ChunkOpen;
      }
      try {
        if (p.token.isCancelled) return (const OpenFailed(null), false);
        final out = await sniffPlaythrough(
          p,
          account.name,
          open,
          upstream,
          limits,
          left,
          allowed: cloudSniffFormats,
        );
        return (out, open.fromStore);
      } finally {
        await open.handle.close();
      }
    }

    var (out, fromStore) = await fetch();
    // The check dropped the stored start, so this one reads upstream: once.
    if (fromStore &&
        out is OpenFailed &&
        out.failure?.cause == RemoteFailureCause.formatUnsupported &&
        !p.token.isCancelled) {
      (out, _) = await fetch();
    }
    if (out is OpenDone) {
      p.answerGen = 1;
      if (cache != null) {
        _logOpened(
          record.uid,
          'from the network, ${p.total} bytes, $storedBefore stored before',
        );
      }
    }
    return out;
  }

  CloudUpstreamOpener _opener(
    _CloudPlaythrough p,
    StorageProvider provider,
    String locator,
    String name, {
    required void Function() onTrackGone,
  }) => CloudUpstreamOpener(
    provider: provider,
    locator: locator,
    origin: p.cloudOrigin,
    sourceName: name,
    limits: limits,
    clock: clock,
    onAuthFailed: sessions.reportAuthFailed,
    onTrackGone: onTrackGone,
    onReachable: onReachable,
    knownSize: p.knownSize,
    isOffline: _isOffline,
  );

  /// For requests nobody waits for: low priority, and no answer is reported to
  /// the account, the song or the server status. The host limiter sees it.
  CloudUpstreamOpener _background(
    _CloudPlaythrough p,
    StorageProvider provider,
    String locator,
    String name,
  ) => CloudUpstreamOpener(
    provider: provider,
    locator: locator,
    origin: p.cloudOrigin,
    sourceName: name,
    limits: limits,
    clock: clock,
    onAuthFailed: (_) {},
    knownSize: p.knownSize,
    isOffline: _isOffline,
    priority: SourcePriority.scan,
  );

  /// The store state of this playback of [record], put on [p]. Null when the
  /// playback leaves the cache alone: the cache is off or still scanning, or
  /// the folder of the account could not be made this user's.
  Future<CacheSession?> _cacheFor(
    _CloudPlaythrough p,
    String uid,
    CloudTrackRecord record, {
    required UpstreamOpener background,
    required Future<bool> Function()? mayKeep,
  }) async {
    final store = this.store;
    final owner = sessions.ownerOf(uid);
    if (store == null || store.capBytes <= 0 || owner == null) return null;
    // Asked twice: the first claim after the system cleared the cache only
    // takes the folder back. A refusal is not remembered.
    if (!await store.claimGroup(StreamRoute.cloud, uid, owner) &&
        !await store.claimGroup(StreamRoute.cloud, uid, owner)) {
      return null;
    }
    final key = StreamKey(StreamRoute.cloud, uid, record.locator);
    final copy = store.lookup(key);
    if (copy != null && _outdated(copy.info, record, uid)) {
      await store.dropCopy(copy);
    }
    // An ended playback would never close its session.
    if (p.ended) return null;
    return p.cacheSession = CacheSession(
      store,
      key,
      trackUid: record.uid,
      revision: record.revision,
      sizeBytes: record.sizeBytes,
      background: background,
      mayKeep: mayKeep,
    );
  }

  /// Asks the source, with its provider borrowed until it answered. Only its
  /// own answer is returned: a failed borrow or question and one given up
  /// throw, which stores nothing and drops nothing.
  Future<bool> _mayKeep(
    StorageProvider provider,
    KeepPolicyProvider policy,
    String locator,
  ) async {
    final end = sessions.borrow(provider);
    final cancel = CancelToken();
    final timer = clock.timer(limits.openDeadline, cancel.cancel);
    try {
      return switch (await policy.mayKeep(locator, cancel: cancel)) {
        Ok(:final value) => value,
        Err(:final error) => throw error,
      };
    } finally {
      timer.cancel();
      end();
    }
  }

  /// A source may forbid a song after it was stored: asked while the copy
  /// plays, and only a plain no drops it.
  Future<void> _dropIfRefused(CacheSession cache) async {
    try {
      if (!await cache.mayKeep!()) await cache.store.drop(cache.key);
    } on Object catch (e) {
      _log.fine('keep check failed (${e.runtimeType})');
    }
  }

  /// Whether the database now describes another file than the one stored. A
  /// source that refreshes songs puts a hash of the tags in `revision`, which
  /// says nothing about the file. An emptied `revision` keeps the copy and its
  /// stamp, to compare once there is one again.
  bool _outdated(StreamEntryInfo stored, CloudTrackRecord now, String uid) {
    final size = now.sizeBytes;
    // A copy made before the database knew the size is held against its own.
    if (size != null && size != (stored.sizeBytes ?? stored.total)) return true;
    if (sessions.traitsOf(uid)?.refreshesSongs ?? false) return false;
    return now.revision != null && now.revision != stored.revision;
  }

  void _logOpened(String trackUid, String what) =>
      _log.info('cloud stream $trackUid: $what');

  void _recordRefusal(
    String url,
    int seq,
    String uid,
    String? kind,
    String name,
    ProxyRefusal why,
  ) {
    memory.record(
      url,
      failureOfRefusal(
        why,
        origin: CloudOrigin(uid, kind: kind),
        sourceName: name,
      ),
      seq: seq,
    );
  }

  void _leave(_CloudPlaythrough p, _OpenCall call) {
    if (call.waiting) {
      call.waiting = false;
      p.waiters--;
    }
    if (p.waiters == 0 && p.refs == 0) p.end();
    _settle(p);
  }

  void _release(_CloudPlaythrough p, _OpenCall call) {
    if (call.onAbandoned == null) return;
    call.onAbandoned = null;
    p.refs--;
    if (p.refs == 0 && p.waiters == 0) p.end();
    _settle(p);
  }

  void _settle(_CloudPlaythrough p, {bool force = false}) {
    if (force || (p.refs <= 0 && p.waiters <= 0)) memory.release(p.url, p);
  }

  @override
  Future<RemoteFailure?> failureOf(Uri uri) async {
    final key = canonicalCloudProxyUrl(uri);
    return key == null ? null : memory.of(key);
  }

  @override
  RemoteFailure? startLost(Uri uri) {
    final key = canonicalCloudProxyUrl(uri);
    if (key == null) return null;
    final p = _live[key];
    if (p == null) return null;
    if (p.startLost) {
      return RemoteFailure(
        RemoteFailureKind.offline,
        origin: p.cloudOrigin,
        sourceName: sourceName(p.cloudOrigin),
        code: codeUnreachable,
      );
    }
    if (!p.fed) {
      final dead = p.dead;
      if (dead != null && dead.failureClass != RemoteFailureClass.track) {
        return dead;
      }
    }
    return null;
  }

  @override
  void prepare(Uri uri) {
    if (_closed || !listener.isUp) return;
    final target = matchCloudProxyPath(
      uri.pathSegments,
      uri.path,
      token: token.value,
    );
    final url = canonicalCloudProxyUrl(uri);
    if (target == null ||
        url == null ||
        uri.port != listener.port ||
        !token.matches(uri.pathSegments.first)) {
      return;
    }
    if (_live[url] != null) return;
    final account = sessions.live(target.uid);
    if (account == null || account.needsLogin) return;
    final prepared = _live.values
        .where((p) => p.prepareOnly && p.cloudOrigin.sourceUid == target.uid)
        .toList();
    while (prepared.length >= limits.preparedPerInstall) {
      prepared.removeAt(0).end();
    }
    final call = _OpenCall(_seq++, Completer<void>().future, clock, limits);
    final p = _begin(url, target, account, call, prepared: true);
    unawaited(p.opened.future.whenComplete(call.dispose));
  }

  @override
  bool dropCached(Uri uri) {
    final url = canonicalCloudProxyUrl(uri);
    final served = url == null ? null : _served[url];
    if (url == null || served == null) return false;
    // A failed read is the file's fault; with nothing on record, the copy an
    // earlier playback left is the only suspect.
    if (!served.broken && !(served.adopted && memory.of(url) == null)) {
      return false;
    }
    // The key names the folder of the account, not its uid.
    final target = matchCloudProxyPath(
      uri.pathSegments,
      uri.path,
      token: token.value,
    );
    final account = target == null ? null : sessions.live(target.uid);
    if (account == null || account.needsLogin) return false;
    _served.remove(url);
    _reloading.add(url);
    // Dropped first, so ending the playback completes nothing into the copy.
    unawaited(served.store.drop(served.key));
    // The reload must not join the playback that failed.
    _live[url]?.end();
    return true;
  }

  @override
  Playthrough? lookup(String url) => _live[url];

  @override
  Future<bool> canServe(String url) async {
    if (_closed) return false;
    final p = _live[url];
    // A dead or uncounted stream answers no without overwriting its failure.
    if (p == null || p.ended || p.refs <= 0 || p.dead != null) return false;
    final account = sessions.live(p.cloudOrigin.sourceUid);
    if (account == null) {
      _recordRefusal(
        url,
        p.seq,
        p.cloudOrigin.sourceUid,
        p.cloudOrigin.kind,
        p.sourceName,
        ProxyRefusal.sourceRemoved,
      );
      p.end();
      return false;
    }
    if (account.needsLogin) {
      memory.record(
        url,
        RemoteFailure(
          RemoteFailureKind.authRequired,
          origin: p.cloudOrigin,
          sourceName: account.name,
        ),
        seq: p.seq,
      );
      p.end();
      return false;
    }
    return true;
  }

  @override
  String sourceName(RemoteOrigin origin) => switch (origin) {
    CloudOrigin(:final sourceUid) => sessions.nameOf(sourceUid),
    PluginOrigin() => '',
  };

  @override
  StreamConnection? connectionFor(Playthrough playthrough) {
    if (playthrough is! _CloudPlaythrough) return null;
    final locator = playthrough.locator;
    if (locator == null) return null;
    final uid = playthrough.cloudOrigin.sourceUid;
    final account = sessions.live(uid);
    final provider = sessions
        .providerFor(uid)
        .fold<StorageProvider?>((p) => p, (_) => null);
    if (account == null || account.needsLogin) return null;
    final target = UpstreamTarget(Uri(), const {});
    if (provider == null) {
      // A stored song plays to its end without one; null would cut it at the
      // next chunk.
      if (!playthrough.fromStore) return null;
      return (
        target: target,
        opener: NoUpstreamOpener(
          failureOfRefusal(
            ProxyRefusal.badAnswer,
            origin: playthrough.cloudOrigin,
            sourceName: account.name,
          ),
        ),
      );
    }
    playthrough.hold(provider, sessions.borrow);
    return (
      target: target,
      opener: _opener(
        playthrough,
        provider,
        locator,
        account.name,
        onTrackGone: () =>
            unawaited(_markCloudGone(uid, playthrough.trackId, locator)),
      ),
    );
  }

  void _dropAccount(String uid) {
    // Ended first: an ended playback adds nothing to what is deleted next.
    _endWhere(
      (p) => p.cloudOrigin.sourceUid == uid,
      ProxyRefusal.sourceRemoved,
    );
    if (store case final store?) unawaited(_claim(store, uid));
  }

  void _endAll() => _endWhere((_) => true, ProxyRefusal.serverDown);

  void _endWhere(bool Function(_CloudPlaythrough) test, ProxyRefusal why) {
    for (final p in _live.values.where(test).toList()) {
      // A prepared stream nobody counts has nothing to record. Existing holds
      // stay until abandonment settles them.
      if (!p.prepareOnly) {
        _recordRefusal(
          p.url,
          p.seq,
          p.cloudOrigin.sourceUid,
          p.cloudOrigin.kind,
          p.sourceName,
          why,
        );
      }
      p.end();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _unlistenDrops();
    for (final p in _live.values.toList()) {
      p.end();
      _settle(p, force: true);
    }
    wake?.close();
    await listener.close();
    if (ownSessions) await sessions.close();
  }
}
