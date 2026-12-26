import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../data/cloud/browse/library_browse_service.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import 'cloud_browse_lookup.dart';
import 'cloud_browse_services.dart';
import 'viewed_cloud_account.dart';

/// State of a paginated cloud library tab (newest, albums, artists, playlists).
final class CloudPagedListState<T> {
  const CloudPagedListState({
    this.accountUid,
    this.items = const [],
    this.nextPageToken,
    this.loading = false,
    this.loadingMore = false,
    this.offline = false,
    this.error,
    this.loadMoreFailed = false,
    this.stalled = false,
  });

  final String? accountUid;
  final List<T> items;
  final String? nextPageToken;
  final bool loading;
  final bool loadingMore;
  final bool offline;
  final SourceError? error;
  final bool loadMoreFailed;

  /// The load stopped at [maxEmptyPages]; only the user goes on.
  final bool stalled;

  bool get hasMore => nextPageToken != null;
}

typedef _LibraryPageLoader<T> = Future<BrowseResult<BrowsePage<T>>> Function(
  LibraryBrowseService service,
  String uid, {
  String? pageToken,
  bool refresh,
  Set<(String, String)>? seen,
  required CancelToken cancel,
});

/// Auto-disposed controller for one paginated cloud library list.
///
/// Cancels its active [CancelToken] on dispose and whenever the viewed account
/// switches, reloading from page 1 for the new account. Owns the traversal's
/// deduplication seen-set so it is reset on refresh and released on dispose.
final class CloudPagedListController<T>
    extends Notifier<CloudPagedListState<T>> {
  CloudPagedListController(this.kind, this._load);

  final String kind;
  final _LibraryPageLoader<T> _load;

  CancelToken? _activeCancel;
  int _requestGen = 0;
  bool _disposed = false;
  Set<(String, String)> _seen = <(String, String)>{};

  @override
  CloudPagedListState<T> build() {
    _disposed = false;
    _seen = <(String, String)>{};
    final uid = ref.watch(viewedCloudAccountUidProvider(kind));
    final service = ref.watch(libraryBrowseServiceProvider(kind));
    ref.onDispose(() {
      _disposed = true;
      _cancelInFlight();
      _seen.clear();
    });
    if (uid == null) {
      return const CloudPagedListState();
    }
    retryAfterUnlock(
      ref,
      kind,
      failed: () => state.error != null,
      retry: () => unawaited(state.loadMoreFailed ? loadMore() : refresh()),
    );
    unawaited(_fetchFirst(service, uid, refresh: false));
    return CloudPagedListState<T>(accountUid: uid, loading: true);
  }

  Future<void> refresh() {
    if (_disposed) return Future.value();
    final uid = state.accountUid;
    if (uid == null) return Future.value();
    final service = ref.read(libraryBrowseServiceProvider(kind));
    return _fetchFirst(service, uid, refresh: true);
  }

  Future<void> loadMore() async {
    if (_disposed) return;
    final current = state;
    final uid = current.accountUid;
    final nextToken = current.nextPageToken;
    if (uid == null ||
        nextToken == null ||
        current.loading ||
        current.loadingMore) {
      return;
    }
    final service = ref.read(libraryBrowseServiceProvider(kind));
    final gen = ++_requestGen;
    final token = _startToken();
    final nextSeen = Set<(String, String)>.of(_seen);
    state = CloudPagedListState<T>(
      accountUid: uid,
      items: current.items,
      nextPageToken: nextToken,
      loadingMore: true,
    );
    try {
      final (:result, :asked, :looped, :capped) = await _loadFilled(
        service,
        uid,
        from: nextToken,
        refresh: false,
        seen: nextSeen,
        cancel: token,
      );
      if (_disposed || gen != _requestGen) return;
      switch (result) {
        case BrowseItems(:final value):
          _seen = nextSeen;
          state = CloudPagedListState<T>(
            accountUid: uid,
            items: [...current.items, ...value.items],
            nextPageToken: looped ? null : value.nextPageToken,
            stalled: capped,
          );
        case BrowseOffline():
          state = CloudPagedListState<T>(
            accountUid: uid,
            items: current.items,
            nextPageToken: asked,
            offline: true,
          );
        case BrowseFailure(:final error):
          state = CloudPagedListState<T>(
            accountUid: uid,
            items: current.items,
            nextPageToken: asked,
            error: error,
            loadMoreFailed: true,
          );
      }
    } catch (error) {
      if (_disposed || gen != _requestGen) return;
      state = CloudPagedListState<T>(
        accountUid: uid,
        items: current.items,
        nextPageToken: nextToken,
        error: browseOperationError(error, 'paged list next page'),
        loadMoreFailed: true,
      );
    } finally {
      _clearToken(token);
    }
  }

  Future<void> _fetchFirst(
    LibraryBrowseService service,
    String uid, {
    required bool refresh,
  }) async {
    final gen = ++_requestGen;
    final token = _startToken();
    final nextSeen = <(String, String)>{};
    final sameAccountRefresh = refresh && state.accountUid == uid;
    final prevItems = sameAccountRefresh ? state.items : <T>[];
    final prevNextToken = sameAccountRefresh ? state.nextPageToken : null;
    if (refresh) {
      state = CloudPagedListState<T>(
        accountUid: uid,
        items: prevItems,
        nextPageToken: prevNextToken,
        loading: true,
      );
    }
    try {
      final (:result, asked: _, :looped, :capped) = await _loadFilled(
        service,
        uid,
        from: null,
        refresh: refresh,
        seen: nextSeen,
        cancel: token,
      );
      if (_disposed || gen != _requestGen) return;
      switch (result) {
        case BrowseItems(:final value):
          _seen = nextSeen;
          state = CloudPagedListState<T>(
            accountUid: uid,
            items: value.items,
            nextPageToken: looped ? null : value.nextPageToken,
            stalled: capped,
          );
        case BrowseOffline():
          state = CloudPagedListState<T>(accountUid: uid, offline: true);
        case BrowseFailure(:final error):
          final keepPrevious =
              sameAccountRefresh &&
              error.kind == SourceErrorKind.rateLimited &&
              prevItems.isNotEmpty;
          state = CloudPagedListState<T>(
            accountUid: uid,
            items: keepPrevious ? prevItems : const [],
            nextPageToken: keepPrevious ? prevNextToken : null,
            error: error,
          );
      }
    } catch (error) {
      if (_disposed || gen != _requestGen) return;
      final err = browseOperationError(error, 'paged list first page');
      final keepPrevious =
          sameAccountRefresh &&
          err.kind == SourceErrorKind.rateLimited &&
          prevItems.isNotEmpty;
      state = CloudPagedListState<T>(
        accountUid: uid,
        items: keepPrevious ? prevItems : const [],
        nextPageToken: keepPrevious ? prevNextToken : null,
        error: err,
      );
    } finally {
      _clearToken(token);
    }
  }

  Future<
    ({
      BrowseResult<BrowsePage<T>> result,
      String? asked,
      bool looped,
      bool capped,
    })
  >
  _loadFilled(
    LibraryBrowseService service,
    String uid, {
    required String? from,
    required bool refresh,
    required Set<(String, String)> seen,
    required CancelToken cancel,
  }) => readPastEmptyPages<BrowsePage<T>>(
    from: from,
    read: (pageToken) => _load(
      service,
      uid,
      pageToken: pageToken,
      refresh: refresh && pageToken == null,
      seen: seen,
      cancel: cancel,
    ),
    isEmpty: (page) => page.items.isEmpty,
    next: (page) => page.nextPageToken,
    failed: (e) => browseOperationError(e, 'paged list page'),
  );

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

final cloudNewestAlbumsProvider = NotifierProvider.autoDispose
    .family<
      CloudPagedListController<CloudAlbumCard>,
      CloudPagedListState<CloudAlbumCard>,
      String
    >(
      (kind) => CloudPagedListController<CloudAlbumCard>(
        kind,
        (service, uid, {pageToken, refresh = false, seen, required cancel}) =>
            service.newest(
              uid,
              pageToken: pageToken,
              refresh: refresh,
              seen: seen,
              cancel: cancel,
            ),
      ),
    );

final cloudAlbumsProvider = NotifierProvider.autoDispose
    .family<
      CloudPagedListController<CloudAlbumCard>,
      CloudPagedListState<CloudAlbumCard>,
      String
    >(
      (kind) => CloudPagedListController<CloudAlbumCard>(
        kind,
        (service, uid, {pageToken, refresh = false, seen, required cancel}) =>
            service.albums(
              uid,
              pageToken: pageToken,
              refresh: refresh,
              seen: seen,
              cancel: cancel,
            ),
      ),
    );

final cloudArtistsProvider = NotifierProvider.autoDispose
    .family<
      CloudPagedListController<CloudArtistCard>,
      CloudPagedListState<CloudArtistCard>,
      String
    >(
      (kind) => CloudPagedListController<CloudArtistCard>(
        kind,
        (service, uid, {pageToken, refresh = false, seen, required cancel}) =>
            service.artists(
              uid,
              pageToken: pageToken,
              refresh: refresh,
              seen: seen,
              cancel: cancel,
            ),
      ),
    );

final cloudPlaylistsProvider = NotifierProvider.autoDispose
    .family<
      CloudPagedListController<CloudPlaylistCard>,
      CloudPagedListState<CloudPlaylistCard>,
      String
    >(
      (kind) => CloudPagedListController<CloudPlaylistCard>(
        kind,
        (service, uid, {pageToken, refresh = false, seen, required cancel}) =>
            service.playlists(
              uid,
              pageToken: pageToken,
              refresh: refresh,
              seen: seen,
              cancel: cancel,
            ),
      ),
    );
