import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../data/cloud/browse/library_browse_service.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import 'cloud_browse_lookup.dart';

/// Family argument for detail providers (`album`, `artist`, `playlist`).
typedef CloudDetailArgs = ({String kind, String id});

typedef _DetailLoader<T> = Future<BrowseResult<T>> Function(
  LibraryBrowseService service,
  String uid,
  String id, {
  bool refresh,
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
    this._invalidate,
    this._hasCached,
  );

  final CloudDetailArgs arg;
  final _DetailLoader<T> _load;
  final _DetailInvalidator _invalidate;
  final _DetailCacheProbe _hasCached;

  CancelToken? _activeCancel;
  int _requestGen = 0;
  bool _disposed = false;
  bool _forceRefresh = false;
  bool _servedFromCache = false;
  bool _bgRefreshing = false;
  String? _accountUid;

  /// True when the current [BrowseItems] value came directly from the session
  /// cache rather than a fresh network fetch.
  bool get servedFromCache => _servedFromCache;

  @override
  Future<BrowseResult<T>?> build() async {
    _disposed = false;
    final forceRefresh = _forceRefresh;
    _forceRefresh = false;
    _servedFromCache = false;
    _bgRefreshing = false;
    final uid = ref.watch(viewedCloudAccountUidProvider(arg.kind));
    _accountUid = uid;
    final service = ref.watch(libraryBrowseServiceProvider(arg.kind));
    ref.onDispose(() {
      _disposed = true;
      _cancelInFlight();
    });
    if (uid == null) return null;
    final wasCached = !forceRefresh && _hasCached(service, uid, arg.id);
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
        _servedFromCache = wasCached && result is BrowseItems<T>;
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

  /// Fetches fresh detail data in the background while keeping the cached
  /// [state] displayed. Updates [state] only on a successful [BrowseItems]
  /// response so offline or transient errors never blank cached content.
  Future<void> refreshInBackground() async {
    if (_disposed || _bgRefreshing) return;
    final uid = _accountUid;
    if (uid == null) return;
    final service = ref.read(libraryBrowseServiceProvider(arg.kind));
    _bgRefreshing = true;
    final gen = ++_requestGen;
    final token = _startToken();
    try {
      final result = await _load(
        service,
        uid,
        arg.id,
        refresh: true,
        cancel: token,
      );
      if (_disposed || gen != _requestGen) return;
      if (result is BrowseItems<T>) {
        _servedFromCache = false;
        state = AsyncData(result);
      }
    } catch (_) {
      // Keep the already-displayed cached detail intact on background error.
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
        (service, uid, id, {refresh = false, required cancel}) =>
            service.album(uid, id, refresh: refresh, cancel: cancel),
        (service, uid, id) => service.invalidateAlbum(uid, id),
        (service, uid, id) => service.hasCachedAlbum(uid, id),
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
        (service, uid, id, {refresh = false, required cancel}) =>
            service.artist(uid, id, refresh: refresh, cancel: cancel),
        (service, uid, id) => service.invalidateArtist(uid, id),
        (service, uid, id) => service.hasCachedArtist(uid, id),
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
        (service, uid, id, {refresh = false, required cancel}) =>
            service.playlist(uid, id, refresh: refresh, cancel: cancel),
        (service, uid, id) => service.invalidatePlaylist(uid, id),
        (service, uid, id) => service.hasCachedPlaylist(uid, id),
      ),
    );

SourceError _safeError(Object error) =>
    error is SourceError ? error : const SourceError(SourceErrorKind.protocol);
