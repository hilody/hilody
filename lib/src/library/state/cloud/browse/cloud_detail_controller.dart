import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../data/cloud/browse/library_browse_service.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import 'cloud_browse_lookup.dart';
import 'cloud_browse_services.dart';
import 'viewed_cloud_account.dart';

final _log = Logger('cloud.detail_controller');

/// Family argument for detail providers (`album`, `artist`, `playlist`).
typedef CloudDetailArgs = ({String kind, String id});

/// Snapshot token identifying the cached [build] eligible for background
/// revalidation, preventing a delayed refresher microtask from cancelling a
/// newer pull-to-refresh or cross-account [build].
typedef CloudBackgroundRefreshToken = ({String uid, int gen});

typedef _DetailLoader<T> = Future<BrowseResult<T>> Function(
  LibraryBrowseService service,
  String uid,
  String id, {
  bool refresh,
  bool revalidate,
  required CancelToken cancel,
});

typedef _DetailInvalidator = void Function(
  LibraryBrowseService service,
  String uid,
  String id,
);

typedef _DetailCacheProbe = bool Function(
  LibraryBrowseService service,
  String uid,
  String id,
);

/// Auto-disposed controller for a cloud library detail screen (album, artist,
/// or playlist). Exposes [refresh] to invalidate the cached service entry and
/// rebuild through Riverpod's single `build` lifecycle, and
/// [refreshInBackground] to revalidate a cached entry without blanking the UI.
final class CloudDetailController<T> extends AsyncNotifier<BrowseResult<T>?> {
  CloudDetailController(
    this.arg,
    this._load,
    this._invalidate, [
    this._hasCached,
    this._canBackgroundRefresh,
  ]);

  final CloudDetailArgs arg;
  final _DetailLoader<T> _load;
  final _DetailInvalidator _invalidate;
  final _DetailCacheProbe? _hasCached;
  final _DetailCacheProbe? _canBackgroundRefresh;

  CancelToken? _activeCancel;
  int _requestGen = 0;
  bool _disposed = false;
  bool _forceRefresh = false;
  bool _servedFromCache = false;
  bool _bgRefreshing = false;
  CloudBackgroundRefreshToken? _backgroundRefreshToken;
  String? _accountUid;

  /// True when the current [BrowseItems] value came directly from the session
  /// cache rather than a fresh network fetch.
  bool get servedFromCache => _servedFromCache;

  /// Non-null when the current cached value is eligible for a background
  /// revalidation (past the service cooldown).
  CloudBackgroundRefreshToken? get backgroundRefreshToken =>
      _backgroundRefreshToken;

  @override
  Future<BrowseResult<T>?> build() async {
    _disposed = false;
    final forceRefresh = _forceRefresh;
    _forceRefresh = false;
    _servedFromCache = false;
    _bgRefreshing = false;
    _backgroundRefreshToken = null;
    final uid = ref.watch(viewedCloudAccountUidProvider(arg.kind));
    _accountUid = uid;
    final service = ref.watch(libraryBrowseServiceProvider(arg.kind));
    ref.onDispose(() {
      _disposed = true;
      _cancelInFlight();
    });
    if (uid == null) return null;
    retryAfterUnlock(
      ref,
      arg.kind,
      failed: () => state.value is BrowseFailure<T>,
      retry: () => unawaited(refresh()),
    );
    final hasCached = _hasCached;
    final wasCached =
        !forceRefresh && hasCached != null && hasCached(service, uid, arg.id);
    final canBgRefresh = _canBackgroundRefresh;
    final bgRefreshDue =
        wasCached &&
        (canBgRefresh == null || canBgRefresh(service, uid, arg.id));
    final gen = ++_requestGen;
    final token = _startToken();
    try {
      final result = await _load(
        service,
        uid,
        arg.id,
        refresh: forceRefresh,
        cancel: token,
      );
      if (!_disposed && gen == _requestGen) {
        final fromCache = wasCached && result is BrowseItems<T>;
        _servedFromCache = fromCache;
        _backgroundRefreshToken = fromCache && bgRefreshDue
            ? (uid: uid, gen: gen)
            : null;
      }
      return result;
    } catch (error) {
      if (_disposed || gen != _requestGen) {
        return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
      }
      return BrowseFailure(_safeError(error));
    } finally {
      _clearToken(token);
    }
  }

  /// Invalidates the corresponding service cache key and triggers a fresh
  /// Riverpod rebuild for the currently viewed account.
  Future<void> refresh() async {
    if (_disposed) return;
    final uid = _accountUid;
    if (uid == null) return;
    final service = ref.read(libraryBrowseServiceProvider(arg.kind));
    _invalidate(service, uid, arg.id);
    _forceRefresh = true;
    ref.invalidateSelf();
    try {
      await future;
    } catch (_) {
      // Provider was disposed or superseded before the refresh settled.
    }
  }

  /// Revalidates a cached detail entry in the background while keeping the
  /// cached [state] displayed. Updates [state] only on a successful
  /// [BrowseItems] response so offline or transient errors keep both the
  /// displayed songs and the session cache intact, and logs non-cancelled
  /// failures at warning level.
  Future<void> refreshInBackground({
    CloudBackgroundRefreshToken? expectedToken,
  }) async {
    if (_disposed || _bgRefreshing || !_servedFromCache || state.isLoading) {
      return;
    }
    final uid = _accountUid;
    if (uid == null) return;
    if (expectedToken != null &&
        (uid != expectedToken.uid || _requestGen != expectedToken.gen)) {
      return;
    }
    final service = ref.read(libraryBrowseServiceProvider(arg.kind));
    final canBgRefresh = _canBackgroundRefresh;
    if (canBgRefresh != null && !canBgRefresh(service, uid, arg.id)) {
      _backgroundRefreshToken = null;
      return;
    }
    _bgRefreshing = true;
    _backgroundRefreshToken = null;
    final gen = ++_requestGen;
    final token = _startToken();
    try {
      final result = await _load(
        service,
        uid,
        arg.id,
        revalidate: true,
        cancel: token,
      );
      if (_disposed || gen != _requestGen) return;
      switch (result) {
        case BrowseItems<T>():
          _servedFromCache = false;
          state = AsyncData(result);
        case BrowseFailure<T>(:final error):
          if (error.kind != SourceErrorKind.cancelled) {
            _log.warning(
              'cloud detail background refresh failed (${arg.kind}): ${error.kind.name}',
            );
          }
        case BrowseOffline<T>():
          _log.warning(
            'cloud detail background refresh skipped (${arg.kind}): offline',
          );
      }
    } on Object catch (e) {
      if (!_disposed && gen == _requestGen) {
        _log.warning(
          'cloud detail background refresh failed (${arg.kind}): ${e.runtimeType}',
        );
      }
    } finally {
      if (gen == _requestGen) {
        _bgRefreshing = false;
      }
      _clearToken(token);
    }
  }

  CancelToken _startToken() {
    _activeCancel?.cancel();
    final token = CancelToken();
    _activeCancel = token;
    return token;
  }

  void _clearToken(CancelToken token) {
    if (identical(_activeCancel, token)) {
      _activeCancel = null;
    }
  }

  void _cancelInFlight() {
    _requestGen++;
    _activeCancel?.cancel();
    _activeCancel = null;
  }
}

/// Auto-disposed album detail provider; cancels its [CancelToken] on dispose,
/// reloads when the viewed account changes, and exposes `.notifier.refresh()`.
final cloudAlbumDetailProvider = AsyncNotifierProvider.autoDispose
    .family<
      CloudDetailController<CloudAlbumDetail>,
      BrowseResult<CloudAlbumDetail>?,
      CloudDetailArgs
    >(
      (arg) => CloudDetailController<CloudAlbumDetail>(
        arg,
        (
          service,
          uid,
          id, {
          refresh = false,
          revalidate = false,
          required cancel,
        }) => service.album(
          uid,
          id,
          refresh: refresh,
          revalidate: revalidate,
          cancel: cancel,
        ),
        (service, uid, id) => service.invalidateAlbum(uid, id),
        (service, uid, id) => service.hasCachedAlbum(uid, id),
        (service, uid, id) => service.canBackgroundRefreshAlbum(uid, id),
      ),
    );

/// Auto-disposed artist detail provider; cancels its [CancelToken] on dispose,
/// reloads when the viewed account changes, and exposes `.notifier.refresh()`.
final cloudArtistDetailProvider = AsyncNotifierProvider.autoDispose
    .family<
      CloudDetailController<CloudArtistDetail>,
      BrowseResult<CloudArtistDetail>?,
      CloudDetailArgs
    >(
      (arg) => CloudDetailController<CloudArtistDetail>(
        arg,
        (
          service,
          uid,
          id, {
          refresh = false,
          revalidate = false,
          required cancel,
        }) => service.artist(uid, id, refresh: refresh, cancel: cancel),
        (service, uid, id) => service.invalidateArtist(uid, id),
      ),
    );

/// Auto-disposed playlist detail provider; cancels its [CancelToken] on
/// dispose, reloads when the viewed account changes, and exposes
/// `.notifier.refresh()`.
final cloudPlaylistDetailProvider = AsyncNotifierProvider.autoDispose
    .family<
      CloudDetailController<CloudPlaylistDetail>,
      BrowseResult<CloudPlaylistDetail>?,
      CloudDetailArgs
    >(
      (arg) => CloudDetailController<CloudPlaylistDetail>(
        arg,
        (
          service,
          uid,
          id, {
          refresh = false,
          revalidate = false,
          required cancel,
        }) => service.playlist(
          uid,
          id,
          refresh: refresh,
          revalidate: revalidate,
          cancel: cancel,
        ),
        (service, uid, id) => service.invalidatePlaylist(uid, id),
        (service, uid, id) => service.hasCachedPlaylist(uid, id),
        (service, uid, id) => service.canBackgroundRefreshPlaylist(uid, id),
      ),
    );

SourceError _safeError(Object error) =>
    error is SourceError ? error : const SourceError(SourceErrorKind.protocol);
