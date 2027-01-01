import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../database/state/database_providers.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../media/domain/track_id.dart';
import '../../../platform/state/network_cost_provider.dart';
import '../../../platform/state/platform_providers.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/state/player_ready.dart';
import '../../../playback/state/stream_store_provider.dart';
import '../../data/cloud/cloud_cover_ref_import.dart';
import '../../data/cloud/cloud_sidecar_cover_import.dart';
import '../../data/cloud/cloud_sidecars.dart';
import '../../data/cloud/cloud_song_refresh.dart';
import '../../data/cloud/enrich_runner.dart' show fetchDeferredCover;
import '../../data/cloud/lyrics/cloud_lyrics_impl.dart';
import '../../data/cloud/playback/cloud_account_sessions.dart';
import '../../data/cloud/playback/cloud_remote_playback.dart';
import '../../domain/cloud/cloud_versions.dart';
import '../../domain/scan/read_rules.dart';
import '../scan/album_grouping_settings.dart';
import '../scan/read_rules_settings.dart';
import 'cloud_account_prefs_provider.dart';
import 'cloud_accounts_providers.dart';
import 'cloud_sync_controller.dart';

final _log = Logger('cloud.play_touch');

/// Shared live cloud account registry and cached providers for playback,
/// lyrics and on-demand source metadata refreshes.
final cloudAccountSessionsProvider = Provider<CloudAccountSessions>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final services = ref.watch(cloudServicesProvider);
  final sync = ref.watch(cloudSyncProvider);
  final sessions = CloudAccountSessions(
    db,
    services.connections,
    isNeedsLogin: (uid) => sync.status(uid).phase == SyncPhase.needsLogin,
    onAuthFailed: sync.reportAuthFailed,
  );
  ref.onDispose(() => unawaited(sessions.close()));
  return sessions;
});

/// Cloud playback engine plugged into `cloudRemotePlaybackProvider` at the
/// composition root.
final cloudPlaybackProvider = Provider<CloudRemotePlayback>((ref) {
  final playback = CloudRemotePlayback(
    db: ref.watch(appDatabaseProvider),
    sessions: ref.watch(cloudAccountSessionsProvider),
    onReachable: ref.watch(cloudSyncProvider).reportReachable,
    networkCost: ref.watch(networkCostProvider),
    store: ref.watch(streamStoreProvider),
    filler: ref.watch(nextFillerProvider),
  );
  ref.onDispose(() => unawaited(playback.close()));
  return playback;
});

/// Session-scoped LRU cache of known-missing cloud lyrics shared between
/// Depth-1 folder browse writes and [cloudLyricsServiceProvider].
final cloudLyricsMissCacheProvider = Provider<CloudLyricsMissCache>((ref) {
  final cache = CloudLyricsMissCache();
  ref.onDispose(cache.clear);
  return cache;
});

/// Cloud lyrics reader plugged into `cloudLyricsProvider` at the composition
/// root.
final cloudLyricsServiceProvider = Provider<CloudLyricsImpl>((ref) {
  final service = CloudLyricsImpl.fromSessions(
    ref.watch(cloudAccountSessionsProvider),
    misses: ref.watch(cloudLyricsMissCacheProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Shared source artwork importer so browse writes and playback refreshes
/// share one in-flight download map.
final cloudCoverRefImportProvider = Provider<CloudCoverRefImport>(
  (ref) => CloudCoverRefImport(
    ref.watch(appDatabaseProvider),
    ref.watch(appPathsProvider).cacheDir.path,
  ),
);

/// Shared sidecar artwork importer so browse writes and playback
/// transitions share one in-flight download map.
final cloudSidecarCoverImportProvider = Provider<CloudSidecarCoverImport>(
  (ref) => CloudSidecarCoverImport(
    ref.watch(appDatabaseProvider),
    ref.watch(appPathsProvider).cacheDir.path,
  ),
);

/// Optional hook triggered when opening Song Info for a source track.
/// Inert by default so widget tests run without cloud services; overridden at
/// the composition root to share the session throttle with playback.
final cloudSongRefreshProvider = Provider<void Function(TrackId)?>((_) => null);

/// Updates account recency once a cloud track is actually opened and playing,
/// and schedules non-blocking deduplicated, throttled source metadata
/// refreshes on opened playback or Song Info open.
class CloudPlayTouch {
  CloudPlayTouch({
    required this.db,
    required this.touchAccount,
    required this.refreshTrack,
    required this.isAccountReady,
    required this.traitsOf,
    this.importSidecarCover,
    this.importListedCover,
    this.fetchFileCover,
    this.onError,
    DateTime Function()? now,
    this.touchThrottle = const Duration(minutes: 1),
    this.refreshThrottle = const Duration(seconds: 30),
    this.maxTrackedRefreshes = 512,
  }) : _now = now ?? DateTime.now;

  final AppDatabase db;
  final Future<void> Function(String uid) touchAccount;
  final Future<void> Function(int trackId) refreshTrack;
  final bool Function(String uid) isAccountReady;
  final CloudSourceTraits? Function(String kind) traitsOf;
  final Future<void> Function(
    int sourceId,
    String uid,
    String coverLocator,
    String coverSrc,
  )?
  importSidecarCover;

  /// Asks a `ThumbnailProvider` for the small picture of a song with no cover.
  final Future<void> Function(int sourceId, String uid, String locator)?
  importListedCover;

  /// Gets the picture inside the file of a song that has only a small one.
  final Future<void> Function(int trackId, String uid, CancelToken cancel)?
  fetchFileCover;
  final void Function(Object error, StackTrace stackTrace)? onError;
  final DateTime Function() _now;
  final Duration touchThrottle;
  final Duration refreshThrottle;
  final int maxTrackedRefreshes;

  final _lastTouched = <String, DateTime>{};
  final _lastRefreshed = <int, DateTime>{};
  final _inFlightTracks = <int>{};
  final _checkingTracks = <int>{};
  (int, int)? _lastPlayKey;
  bool _disposed = false;
  int? _playing;

  /// The file cover being fetched, for [_playing].
  CancelToken? _coverCancel;

  void dispose() {
    _disposed = true;
    _coverCancel?.cancel();
  }

  /// Reacts to an opened playing entry from the player (after `urlFor`, proxy
  /// open and engine load have succeeded with play intent active).
  void onOpenedPlaying(({int entryId, TrackId trackId, int loadId})? play) {
    if (_disposed || play == null) return;
    final key = (play.entryId, play.loadId);
    if (key == _lastPlayKey) return;
    _lastPlayKey = key;
    if (play.trackId.value != _playing) {
      _playing = play.trackId.value;
      _coverCancel?.cancel();
      _coverCancel = null;
    }
    unawaited(_onTrackStarted(play.trackId));
  }

  Future<void> _onTrackStarted(TrackId id) async {
    if (_disposed) return;
    final ({String uid, String kind})? source;
    try {
      source = await _sourceOf(id.value);
    } on Object catch (e, st) {
      _log.fine('cloud play lookup failed (${e.runtimeType})');
      if (!_disposed) onError?.call(e, st);
      return;
    }
    if (_disposed || source == null) return;
    if (!SourceKind.isCloud(source.kind)) return;
    await _maybeTouch(source.uid);
    if (_disposed) return;
    if (traitsOf(source.kind)?.refreshesSongs ?? false) {
      refreshSong(id, uid: source.uid);
    }
    if (traitsOf(source.kind)?.hasFileNames ?? false) {
      _maybeImportSidecarCover(id.value, source.uid);
    }
    if (traitsOf(source.kind) != null) {
      _maybeFetchFileCover(id.value, source.uid);
    }
  }

  void _maybeFetchFileCover(int trackId, String uid) {
    final fetch = fetchFileCover;
    if (_disposed ||
        fetch == null ||
        !isAccountReady(uid) ||
        trackId != _playing ||
        _coverCancel != null) {
      return;
    }
    final cancel = _coverCancel = CancelToken();
    unawaited(() async {
      try {
        // Most songs have nothing waiting: their source is not opened.
        final waiting = await db
            .customSelect(
              'SELECT 1 FROM tracks WHERE id = ? AND cover_scan_version = ?',
              variables: [
                Variable.withInt(trackId),
                Variable.withInt(cloudCoverDeferred),
              ],
            )
            .get();
        if (waiting.isEmpty || cancel.isCancelled) return;
        await fetch(trackId, uid, cancel);
      } on Object catch (e) {
        // Silent: the next play asks again.
        _log.fine('file cover fetch failed (${e.runtimeType})');
      } finally {
        if (identical(_coverCancel, cancel)) _coverCancel = null;
      }
    }());
  }

  void _maybeImportSidecarCover(int trackId, String uid) {
    final runImport = importSidecarCover;
    if (_disposed || runImport == null || !isAccountReady(uid)) return;
    unawaited(_runSidecarCover(trackId, uid, runImport));
  }

  Future<void> _runSidecarCover(
    int trackId,
    String uid,
    Future<void> Function(
      int sourceId,
      String uid,
      String coverLocator,
      String coverSrc,
    )
    runImport,
  ) async {
    try {
      if (_disposed) return;
      final row = await db
          .customSelect(
            'SELECT t.source_id, t.locator, t.cover_key, td.cover_src '
            'FROM tracks t '
            'JOIN sources s ON s.id = t.source_id '
            'LEFT JOIN track_details td ON td.track_id = t.id '
            'WHERE t.id = ? AND s.uid = ? '
            'AND s.deleted_at IS NULL',
            variables: [Variable.withInt(trackId), Variable.withString(uid)],
          )
          .getSingleOrNull();
      if (_disposed || row == null) return;
      if (row.readNullable<String>('cover_key') != null) return;
      final coverSrc = row.readNullable<String>('cover_src');
      if (coverSrc == null || coverSrc.isEmpty) {
        await importListedCover?.call(
          row.read<int>('source_id'),
          uid,
          row.read<String>('locator'),
        );
        return;
      }
      final coverLocator = CloudSidecars.coverPath(coverSrc);
      if (coverLocator.isEmpty) return;
      await runImport(row.read<int>('source_id'), uid, coverLocator, coverSrc);
    } on Object catch (e, st) {
      _log.fine('sidecar play cover import failed (${e.runtimeType})');
      if (!_disposed) onError?.call(e, st);
    }
  }

  bool _isRefreshThrottled(int trackId, DateTime current) {
    final previous = _lastRefreshed[trackId];
    return previous != null && current.difference(previous) < refreshThrottle;
  }

  void _recordRefresh(int trackId, DateTime current) {
    if (maxTrackedRefreshes <= 0) return;
    _lastRefreshed.remove(trackId);
    while (_lastRefreshed.length >= maxTrackedRefreshes) {
      _lastRefreshed.remove(_lastRefreshed.keys.first);
    }
    _lastRefreshed[trackId] = current;
  }

  /// Schedules a fire-and-forget source metadata refresh when the track
  /// belongs to a live, signed-in source account, deduplicating in-flight
  /// calls and throttling rapid replays per track via [refreshThrottle].
  void refreshSong(TrackId id, {String? uid}) {
    if (_disposed) return;
    final rawId = id.value;
    final current = _now();
    if (_inFlightTracks.contains(rawId) ||
        _isRefreshThrottled(rawId, current)) {
      return;
    }
    if (uid != null) {
      if (!isAccountReady(uid)) return;
      _inFlightTracks.add(rawId);
      _recordRefresh(rawId, current);
      unawaited(_runRefresh(rawId));
      return;
    }
    if (!_checkingTracks.add(rawId)) return;
    unawaited(_resolveAndRefresh(rawId));
  }

  Future<void> _resolveAndRefresh(int trackId) async {
    try {
      final source = await _sourceOf(trackId);
      final current = _now();
      if (_disposed ||
          source == null ||
          traitsOf(source.kind)?.refreshesSongs != true ||
          !isAccountReady(source.uid) ||
          _isRefreshThrottled(trackId, current) ||
          !_inFlightTracks.add(trackId)) {
        return;
      }
      _recordRefresh(trackId, current);
    } on Object catch (e, st) {
      _log.fine('song refresh lookup failed (${e.runtimeType})');
      if (!_disposed) onError?.call(e, st);
      return;
    } finally {
      _checkingTracks.remove(trackId);
    }
    if (_disposed) {
      _inFlightTracks.remove(trackId);
      return;
    }
    await _runRefresh(trackId);
  }

  Future<void> _maybeTouch(String uid) async {
    if (_disposed) return;
    final current = _now();
    final previous = _lastTouched[uid];
    if (previous != null && current.difference(previous) < touchThrottle) {
      return;
    }
    _lastTouched[uid] = current;
    try {
      await touchAccount(uid);
    } on Object catch (e, st) {
      _log.fine('cloud account touch failed (${e.runtimeType})');
      if (!_disposed) onError?.call(e, st);
    }
  }

  Future<void> _runRefresh(int trackId) async {
    try {
      if (_disposed) return;
      await refreshTrack(trackId);
    } on SourceError catch (e, st) {
      _log.fine('song refresh failed (${e.kind.name})');
      if (!_disposed) onError?.call(e, st);
    } on Object catch (e, st) {
      _log.fine('song refresh failed (${e.runtimeType})');
      if (!_disposed) onError?.call(e, st);
    } finally {
      _inFlightTracks.remove(trackId);
    }
  }

  Future<({String uid, String kind})?> _sourceOf(int trackId) async {
    final row = await db
        .customSelect(
          'SELECT s.uid, s.kind '
          'FROM tracks t JOIN sources s ON s.id = t.source_id '
          'WHERE t.id = ? AND s.deleted_at IS NULL',
          variables: [Variable.withInt(trackId)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    return (uid: row.read<String>('uid'), kind: row.read<String>('kind'));
  }
}

final cloudPlayTouchProvider = Provider<CloudPlayTouch>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final sessions = ref.watch(cloudAccountSessionsProvider);
  final sync = ref.watch(cloudSyncProvider);
  final albumGrouping = ref.watch(albumGroupingRunnerProvider);
  final covers = ref.watch(cloudCoverRefImportProvider);
  final sidecarCovers = ref.watch(cloudSidecarCoverImportProvider);
  StorageProvider? providerFor(String uid) =>
      sessions.providerFor(uid).fold<StorageProvider?>((p) => p, (_) => null);
  // A blocked source is not asked for a song or a cover.
  CloudSourceTraits? traitsOf(String kind) =>
      ref.mounted && ref.read(cloudSourceBlockProvider(kind)) == null
      ? cloudSourceTraitsOf(ref, kind)
      : null;
  final refresher = CloudSongRefresh(
    db,
    providerFor: providerFor,
    borrow: sessions.borrow,
    traitsOf: traitsOf,
    // Metadata 401 stays on the metadata path so active playback sessions are
    // never invalidated by a background getSong failure.
    reportAuthFailed: (_) async => _log.fine('song refresh auth failed'),
    covers: covers,
    readRules: () =>
        ref.mounted ? ref.read(currentReadRulesProvider) : LibraryReadRules(),
    runLibraryPasses: (keys) => albumGrouping.run(baseTitleKeys: keys),
  );
  Future<void> borrowed(
    String uid,
    Future<void> Function(StorageProvider provider) body,
  ) async {
    await sessions.ready;
    if (!ref.mounted) return;
    final provider = providerFor(uid);
    if (provider == null) return;
    final end = sessions.borrow(provider);
    try {
      await body(provider);
    } finally {
      end();
    }
  }

  final touch = CloudPlayTouch(
    db: db,
    traitsOf: traitsOf,
    touchAccount: (uid) async {
      if (!ref.mounted) return;
      await ref.read(cloudAccountPrefsProvider.notifier).touch(uid);
    },
    refreshTrack: (trackId) async {
      await sessions.ready;
      if (!ref.mounted) return;
      await refresher.refresh(trackId);
    },
    importSidecarCover: (sourceId, uid, coverLocator, coverSrc) => borrowed(
      uid,
      (provider) => sidecarCovers.load(
        sourceId,
        coverLocator: coverLocator,
        coverSrc: coverSrc,
        provider: provider,
        cancel: CancelToken(),
      ),
    ),
    importListedCover: (sourceId, uid, locator) =>
        borrowed(uid, (provider) async {
          if (provider is! ThumbnailProvider) return;
          await sidecarCovers.loadListed(
            sourceId,
            locator,
            provider,
            CancelToken(),
          );
        }),
    fetchFileCover: (trackId, uid, cancel) => borrowed(uid, (provider) async {
      // Only such a source leaves a picture for later.
      if (provider is! ThumbnailProvider || provider is! RangeReadProvider) {
        return;
      }
      await fetchDeferredCover(
        db,
        provider as RangeReadProvider,
        ref.read(appPathsProvider).cacheDir,
        uid,
        trackId,
        cancel,
      );
    }),
    isAccountReady: (uid) =>
        ref.mounted && sync.status(uid).phase != SyncPhase.needsLogin,
  );
  ref.onDispose(touch.dispose);
  return touch;
});

/// Attaches [CloudPlayTouch] to [openedPlayingProvider] once the player exists.
/// Watching [playerCreatedProvider] first ensures the player is never created
/// while a widget builds.
final cloudPlayTouchBootstrapProvider = Provider<void>((ref) {
  if (!ref.watch(playerCreatedProvider)) return;
  final touch = ref.watch(cloudPlayTouchProvider);
  ref.listen(openedPlayingProvider, (_, next) {
    final play = next.value;
    if (play != null) touch.onOpenedPlaying(play);
  }, fireImmediately: true);
});
