import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../storage/domain/cloud/browse/browse_page.dart';
import '../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../../storage/domain/cloud/browse/folder_cloud_browse.dart';
import '../../../../storage/domain/cloud/browse/library_cloud_browse.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import '../../../domain/cloud/browse/browse_search_filter.dart';
import 'cloud_browse_providers.dart';

/// Which browse capability surface the search controller targets.
///
/// The controller still checks the adapter at runtime via `is LibraryCloudBrowse`
/// or `is FolderCloudBrowse` so dual-capability adapters work cleanly on either
/// surface.
enum CloudSearchSurface { library, folder }

/// State of cloud browse search for the viewed account.
sealed class CloudSearchState {
  const CloudSearchState();
}

final class CloudSearchIdle extends CloudSearchState {
  const CloudSearchIdle();
}

final class CloudSearchLoading extends CloudSearchState {
  const CloudSearchLoading(this.query);

  final String query;
}

final class CloudSearchLibraryResults extends CloudSearchState {
  const CloudSearchLibraryResults({
    required this.query,
    required this.result,
    this.loadingMoreSongs = false,
  });

  final String query;
  final CloudLibrarySearchResult result;
  final bool loadingMoreSongs;

  bool get hasMoreSongs => result.songs.nextPageToken != null;
  bool get isEmpty =>
      result.songs.items.isEmpty &&
      result.albums.items.isEmpty &&
      result.artists.items.isEmpty;
}

final class CloudSearchFolderResults extends CloudSearchState {
  const CloudSearchFolderResults({
    required this.query,
    required this.folders,
    required this.files,
    required this.isLocalFilter,
    this.nextPageToken,
    this.loadingMore = false,
  });

  final String query;
  final List<BrowsedFolder> folders;
  final List<BrowsedFile> files;

  /// True when results were filtered locally from entries already listed in
  /// the session (e.g. WebDAV, where `supportsServerSearch` is false).
  final bool isLocalFilter;
  final String? nextPageToken;
  final bool loadingMore;

  bool get hasMore => !isLocalFilter && nextPageToken != null;
  bool get isEmpty => folders.isEmpty && files.isEmpty;
}

final class CloudSearchOffline extends CloudSearchState {
  const CloudSearchOffline(this.query);

  final String query;
}

final class CloudSearchFailure extends CloudSearchState {
  const CloudSearchFailure(this.query, this.error);

  final String query;
  final SourceError error;
}

/// Auto-disposed search controller with 300 ms debounce and cancellation of
/// in-flight calls on every new query, account switch, or dispose.
final class CloudSearchController extends Notifier<CloudSearchState> {
  CloudSearchController(this.kind, this.surface);

  static const Duration debounceDuration = Duration(milliseconds: 300);

  final String kind;
  final CloudSearchSurface surface;

  Timer? _debounceTimer;
  CancelToken? _activeCancel;
  int _requestGen = 0;
  bool _disposed = false;
  String? _accountUid;

  @override
  CloudSearchState build() {
    _disposed = false;
    _accountUid = ref.watch(viewedCloudAccountUidProvider(kind));
    ref.onDispose(() {
      _disposed = true;
      _cancelPendingAndInFlight();
    });
    return const CloudSearchIdle();
  }

  /// Updates the search query. Debounces by 300 ms and cancels any previous
  /// in-flight search immediately. A blank query resets to [CloudSearchIdle]
  /// without issuing any call.
  void setQuery(String rawQuery) {
    if (_disposed) return;
    _cancelPendingAndInFlight();

    final query = rawQuery.trim();
    final uid = _accountUid;
    if (query.isEmpty || uid == null) {
      state = const CloudSearchIdle();
      return;
    }

    final gen = ++_requestGen;
    state = CloudSearchLoading(query);
    _debounceTimer = Timer(debounceDuration, () {
      _debounceTimer = null;
      unawaited(_execute(uid, query, gen));
    });
  }

  /// Clears the query and cancels any pending or in-flight search.
  void clear() => setQuery('');

  /// Loads the next page of songs (library search) or folder hits (server-side
  /// folder search).
  Future<void> loadMore() async {
    if (_disposed) return;
    final uid = _accountUid;
    if (uid == null) return;

    switch (state) {
      case CloudSearchLibraryResults(
        :final query,
        :final result,
        :final loadingMoreSongs,
      ):
        final nextToken = result.songs.nextPageToken;
        if (nextToken == null || loadingMoreSongs) return;
        final gen = ++_requestGen;
        final token = _startToken();
        state = CloudSearchLibraryResults(
          query: query,
          result: result,
          loadingMoreSongs: true,
        );
        final response = await ref
            .read(libraryBrowseServiceProvider(kind))
            .search(uid, query, pageToken: nextToken, cancel: token);
        if (_disposed || gen != _requestGen) return;
        _clearToken(token);
        switch (response) {
          case BrowseItems(:final value):
            state = CloudSearchLibraryResults(
              query: query,
              result: CloudLibrarySearchResult(
                songs: BrowsePage<CloudSongItem>(
                  items: [...result.songs.items, ...value.songs.items],
                  nextPageToken: value.songs.nextPageToken,
                ),
                albums: result.albums,
                artists: result.artists,
              ),
            );
          case BrowseOffline():
            state = CloudSearchOffline(query);
          case BrowseFailure(:final error):
            state = CloudSearchFailure(query, error);
        }
      case CloudSearchFolderResults(
        :final query,
        :final folders,
        :final files,
        :final isLocalFilter,
        :final nextPageToken,
        :final loadingMore,
      ):
        if (isLocalFilter || nextPageToken == null || loadingMore) return;
        final gen = ++_requestGen;
        final token = _startToken();
        state = CloudSearchFolderResults(
          query: query,
          folders: folders,
          files: files,
          isLocalFilter: false,
          nextPageToken: nextPageToken,
          loadingMore: true,
        );
        final response = await ref
            .read(folderBrowseServiceProvider(kind))
            .searchServer(uid, query, pageToken: nextPageToken, cancel: token);
        if (_disposed || gen != _requestGen) return;
        _clearToken(token);
        switch (response) {
          case BrowseItems(:final value):
            state = CloudSearchFolderResults(
              query: query,
              folders: [...folders, ...value.folders],
              files: [...files, ...value.files],
              isLocalFilter: false,
              nextPageToken: value.nextPageToken,
            );
          case BrowseOffline():
            state = CloudSearchOffline(query);
          case BrowseFailure(:final error):
            state = CloudSearchFailure(query, error);
        }
      case CloudSearchIdle() ||
          CloudSearchLoading() ||
          CloudSearchOffline() ||
          CloudSearchFailure():
        return;
    }
  }

  Future<void> _execute(String uid, String query, int gen) async {
    if (_disposed || gen != _requestGen) return;
    final token = _startToken();
    final adapter = await ref.read(cloudBrowseLookupProvider)(uid);
    if (_disposed || gen != _requestGen || token.isCancelled) return;

    switch (surface) {
      case CloudSearchSurface.library:
        if (adapter is! LibraryCloudBrowse) {
          _clearToken(token);
          state = CloudSearchFailure(
            query,
            const SourceError(SourceErrorKind.notThisProtocol),
          );
          return;
        }
        final response = await ref
            .read(libraryBrowseServiceProvider(kind))
            .search(uid, query, cancel: token);
        if (_disposed || gen != _requestGen) return;
        _clearToken(token);
        switch (response) {
          case BrowseItems(:final value):
            state = CloudSearchLibraryResults(query: query, result: value);
          case BrowseOffline():
            state = CloudSearchOffline(query);
          case BrowseFailure(:final error):
            state = CloudSearchFailure(query, error);
        }
      case CloudSearchSurface.folder:
        if (adapter is! FolderCloudBrowse) {
          _clearToken(token);
          state = CloudSearchFailure(
            query,
            const SourceError(SourceErrorKind.notThisProtocol),
          );
          return;
        }
        if (!adapter.supportsServerSearch) {
          _clearToken(token);
          final session = ref.read(folderSessionEntriesProvider);
          final hits = filterListedFolderEntries(
            folders: session.foldersOf(uid),
            files: session.filesOf(uid),
            query: query,
          );
          state = CloudSearchFolderResults(
            query: query,
            folders: hits.folders,
            files: hits.files,
            isLocalFilter: true,
          );
          return;
        }
        final response = await ref
            .read(folderBrowseServiceProvider(kind))
            .searchServer(uid, query, cancel: token);
        if (_disposed || gen != _requestGen) return;
        _clearToken(token);
        switch (response) {
          case BrowseItems(:final value):
            state = CloudSearchFolderResults(
              query: query,
              folders: value.folders,
              files: value.files,
              isLocalFilter: false,
              nextPageToken: value.nextPageToken,
            );
          case BrowseOffline():
            state = CloudSearchOffline(query);
          case BrowseFailure(:final error):
            state = CloudSearchFailure(query, error);
        }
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

  void _cancelPendingAndInFlight() {
    _requestGen++;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _activeCancel?.cancel();
    _activeCancel = null;
  }
}

/// Auto-disposed search provider for structured music libraries (e.g. Subsonic).
final cloudLibrarySearchProvider = NotifierProvider.autoDispose
    .family<CloudSearchController, CloudSearchState, String>(
      (kind) => CloudSearchController(kind, CloudSearchSurface.library),
    );

/// Auto-disposed search provider for folder-tree accounts (e.g. WebDAV).
final cloudFolderSearchProvider = NotifierProvider.autoDispose
    .family<CloudSearchController, CloudSearchState, String>(
      (kind) => CloudSearchController(kind, CloudSearchSurface.folder),
    );
