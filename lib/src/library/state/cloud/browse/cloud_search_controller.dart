import 'dart:async';

import 'package:flutter/foundation.dart' show protected, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../data/cloud/browse/folder_browse_service.dart';
import '../../../data/cloud/browse/library_browse_service.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import '../../../domain/cloud/browse/browse_search_filter.dart';
import 'cloud_browse_lookup.dart';
import 'cloud_browse_services.dart';
import 'folder_session_entries.dart';
import 'viewed_cloud_account.dart';

/// Which browse capability surface the search controller targets.
///
/// The controller delegates to the per-capability service, which inspects the
/// adapter at runtime via `is LibraryCloudBrowse` or `is FolderCloudBrowse` so
/// dual-capability adapters work cleanly on either surface.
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
    this.loadMoreOffline = false,
    this.loadMoreError,
  });

  final String query;
  final CloudLibrarySearchResult result;
  final bool loadingMoreSongs;
  final bool loadMoreOffline;
  final SourceError? loadMoreError;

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
    this.libraryFiles = const [],
    this.nextPageToken,
    this.loadingMore = false,
    this.loadMoreOffline = false,
    this.loadMoreError,
    this.stalled = false,
    this.serverError,
  });

  final String query;
  final List<BrowsedFolder> folders;
  final List<BrowsedFile> files;

  /// True when the search was made on the device, from entries listed in the
  /// session and Library songs (e.g. WebDAV, where `supportsServerSearch` is
  /// false).
  final bool isLocalFilter;

  /// The Library matches, kept for filtering again when the session changes.
  final List<BrowsedFile> libraryFiles;
  final String? nextPageToken;
  final bool loadingMore;
  final bool loadMoreOffline;
  final SourceError? loadMoreError;

  /// The load stopped at [maxEmptyPages]; only the user goes on.
  final bool stalled;

  /// Why the server did not answer, when the rows are what the device knows.
  final SourceError? serverError;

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
base class CloudSearchController extends Notifier<CloudSearchState> {
  CloudSearchController(this.kind, this.surface);

  static const Duration debounceDuration = Duration(milliseconds: 300);

  final String kind;
  final CloudSearchSurface surface;

  Timer? _debounceTimer;
  CancelToken? _activeCancel;
  int _requestGen = 0;
  bool _disposed = false;
  String? _accountUid;
  String? _folderId;

  /// The folder the query is searched in, null for the whole account.
  String? get folderId => _folderId;

  /// Whether a debounce timer is currently active.
  @visibleForTesting
  bool get hasPendingDebounceTimer => _debounceTimer?.isActive ?? false;

  /// The account searched, null when there is none; called by [build], so
  /// what it watches rebuilds the search.
  @protected
  String? watchAccount() {
    final uid = ref.watch(viewedCloudAccountUidProvider(kind));
    ref.watch(accountBrowseRunnerProvider(kind));
    return uid;
  }

  @protected
  LibraryBrowseService get libraryService =>
      ref.read(libraryBrowseServiceProvider(kind));

  @protected
  FolderBrowseService get folderService =>
      ref.read(folderBrowseServiceProvider(kind));

  /// Cancels what runs and leaves [state] as it is: for a search off screen,
  /// which may not change it there.
  @protected
  void cancelRun() => _cancelPendingAndInFlight();

  /// Asks again for the next page that [cancelRun] cut off.
  @protected
  Future<void> restartPage() {
    switch (state) {
      case CloudSearchLibraryResults(
        :final query,
        :final result,
        loadingMoreSongs: true,
      ):
        state = CloudSearchLibraryResults(query: query, result: result);
      case CloudSearchFolderResults(
        :final query,
        :final folders,
        :final files,
        :final nextPageToken,
        loadingMore: true,
      ):
        state = CloudSearchFolderResults(
          query: query,
          folders: folders,
          files: files,
          isLocalFilter: false,
          nextPageToken: nextPageToken,
        );
      case _:
        return Future.value();
    }
    return loadMore();
  }

  @override
  CloudSearchState build() {
    _disposed = false;
    _accountUid = watchAccount();
    void Function()? removeSessionListener;
    if (surface == CloudSearchSurface.folder) {
      removeSessionListener = ref
          .read(folderSessionEntriesProvider)
          .addListener(_onSessionEntriesChanged);
    }
    ref.onDispose(() {
      _disposed = true;
      removeSessionListener?.call();
      _cancelPendingAndInFlight();
    });
    retryAfterUnlock(
      ref,
      kind,
      failed: () => switch (state) {
        CloudSearchFailure() => true,
        CloudSearchLibraryResults(:final loadMoreError) ||
        CloudSearchFolderResults(:final loadMoreError) => loadMoreError != null,
        CloudSearchIdle() ||
        CloudSearchLoading() ||
        CloudSearchOffline() => false,
      },
      retry: () =>
          unawaited(state is CloudSearchFailure ? refresh() : loadMore()),
    );
    return const CloudSearchIdle();
  }

  void _onSessionEntriesChanged(String uid) {
    if (_disposed || uid != _accountUid) return;
    final current = state;
    if (current is! CloudSearchFolderResults || !current.isLocalFilter) {
      return;
    }
    state = _localResults(
      uid,
      current.query,
      current.libraryFiles,
      current.serverError,
    );
  }

  CloudSearchFolderResults _localResults(
    String uid,
    String query,
    List<BrowsedFile> libraryFiles,
    SourceError? serverError,
  ) {
    final session = ref.read(folderSessionEntriesProvider);
    var filtered = filterListedFolderEntries(
      folders: session.foldersOf(uid),
      files: session.filesOf(uid),
      query: query,
    );
    if (_folderId case final folderId?) {
      filtered = hitsInFolder(filtered, folderId);
    }
    return CloudSearchFolderResults(
      query: query,
      folders: filtered.folders,
      files: withLibraryHits(filtered.files, libraryFiles),
      libraryFiles: libraryFiles,
      isLocalFilter: true,
      serverError: serverError,
    );
  }

  /// Updates the search query. Debounces by 300 ms and cancels any previous
  /// in-flight search immediately. A blank query resets to [CloudSearchIdle]
  /// without issuing any call. A folder search stays in [folderId], also when
  /// asked again or read further.
  void setQuery(String rawQuery, {String? folderId}) {
    if (_disposed) return;
    _cancelPendingAndInFlight();
    _folderId = folderId;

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

  /// Asks the whole account again for the query on screen, for when the folder
  /// it was searched in may be gone.
  void searchWholeAccount() {
    _folderId = null;
    unawaited(refresh());
  }

  /// Clears the query and cancels any pending or in-flight search.
  void clear() => setQuery('');

  /// Re-runs the active search query immediately (skipping debounce), used by
  /// pull-to-refresh, F5, and busy auto-reload.
  Future<void> refresh([String? rawQuery]) {
    if (_disposed) return Future.value();
    final uid = _accountUid;
    final query =
        (rawQuery ??
                switch (state) {
                  CloudSearchLoading(:final query) => query,
                  CloudSearchLibraryResults(:final query) => query,
                  CloudSearchFolderResults(:final query) => query,
                  CloudSearchOffline(:final query) => query,
                  CloudSearchFailure(:final query) => query,
                  CloudSearchIdle() => '',
                })
            .trim();
    if (query.isEmpty || uid == null) return Future.value();
    _cancelPendingAndInFlight();
    final gen = ++_requestGen;
    state = CloudSearchLoading(query);
    return _execute(uid, query, gen);
  }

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
        final service = libraryService;
        final gen = ++_requestGen;
        final token = _startToken();
        state = CloudSearchLibraryResults(
          query: query,
          result: result,
          loadingMoreSongs: true,
        );
        try {
          final (
            result: response,
            :asked,
            :looped,
            capped: _,
          ) = await readPastEmptyPages(
            from: nextToken,
            read: (pageToken) =>
                service.search(uid, query, pageToken: pageToken, cancel: token),
            isEmpty: (page) => page.songs.items.isEmpty,
            next: (page) => page.songs.nextPageToken,
            failed: (e) => browseOperationError(e, 'search library next page'),
          );
          if (_disposed || gen != _requestGen) return;
          switch (response) {
            case BrowseItems(:final value):
              state = CloudSearchLibraryResults(
                query: query,
                result: CloudLibrarySearchResult(
                  songs: BrowsePage<CloudSongItem>(
                    items: [...result.songs.items, ...value.songs.items],
                    nextPageToken: looped ? null : value.songs.nextPageToken,
                  ),
                  albums: result.albums,
                  artists: result.artists,
                ),
              );
            case BrowseOffline():
              state = CloudSearchLibraryResults(
                query: query,
                result: _resumeAt(result, asked),
                loadMoreOffline: true,
              );
            case BrowseFailure(:final error):
              state = CloudSearchLibraryResults(
                query: query,
                result: _resumeAt(result, asked),
                loadMoreError: error,
              );
          }
        } catch (error) {
          if (_disposed || gen != _requestGen) return;
          state = CloudSearchLibraryResults(
            query: query,
            result: result,
            loadMoreError: browseOperationError(
              error,
              'search library next page',
            ),
          );
        } finally {
          _clearToken(token);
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
        final service = folderService;
        final folderId = _folderId;
        // A server repeats on a later page what the first one already shows.
        final shownFolders = {for (final f in folders) f.folder.id};
        final shownFiles = {for (final f in files) f.item.locator};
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
        try {
          final (
            result: response,
            :asked,
            :looped,
            :capped,
          ) = await readPastEmptyPages(
            from: nextPageToken,
            read: (pageToken) => service.searchServer(
              uid,
              query,
              pageToken: pageToken,
              folderId: folderId,
              cancel: token,
            ),
            isEmpty: (page) =>
                page.folders.every((f) => shownFolders.contains(f.folder.id)) &&
                page.files.every((f) => shownFiles.contains(f.item.locator)),
            next: (page) => page.nextPageToken,
            failed: (e) => browseOperationError(e, 'search folder next page'),
          );
          if (_disposed || gen != _requestGen) return;
          switch (response) {
            case BrowseItems(:final value):
              state = CloudSearchFolderResults(
                query: query,
                folders: [
                  ...folders,
                  for (final f in value.folders)
                    if (shownFolders.add(f.folder.id)) f,
                ],
                files: [
                  ...files,
                  for (final f in value.files)
                    if (shownFiles.add(f.item.locator)) f,
                ],
                isLocalFilter: false,
                nextPageToken: looped ? null : value.nextPageToken,
                stalled: capped,
              );
            case BrowseOffline():
              state = CloudSearchFolderResults(
                query: query,
                folders: folders,
                files: files,
                isLocalFilter: false,
                nextPageToken: asked,
                loadMoreOffline: true,
              );
            case BrowseFailure(:final error):
              state = CloudSearchFolderResults(
                query: query,
                folders: folders,
                files: files,
                isLocalFilter: false,
                nextPageToken: asked,
                loadMoreError: error,
              );
          }
        } catch (error) {
          if (_disposed || gen != _requestGen) return;
          state = CloudSearchFolderResults(
            query: query,
            folders: folders,
            files: files,
            isLocalFilter: false,
            nextPageToken: nextPageToken,
            loadMoreError: browseOperationError(
              error,
              'search folder next page',
            ),
          );
        } finally {
          _clearToken(token);
        }
      case CloudSearchIdle() ||
          CloudSearchLoading() ||
          CloudSearchOffline() ||
          CloudSearchFailure():
        return;
    }
  }

  CloudLibrarySearchResult _resumeAt(
    CloudLibrarySearchResult shown,
    String? token,
  ) => CloudLibrarySearchResult(
    songs: BrowsePage(items: shown.songs.items, nextPageToken: token),
    albums: shown.albums,
    artists: shown.artists,
  );

  Future<void> _execute(String uid, String query, int gen) async {
    if (_disposed || gen != _requestGen) return;
    final token = _startToken();

    try {
      switch (surface) {
        case CloudSearchSurface.library:
          final service = libraryService;
          final (
            result: response,
            asked: _,
            :looped,
            capped: _,
          ) = await readPastEmptyPages(
            read: (pageToken) =>
                service.search(uid, query, pageToken: pageToken, cancel: token),
            isEmpty: (page) =>
                page.songs.items.isEmpty &&
                page.albums.items.isEmpty &&
                page.artists.items.isEmpty,
            next: (page) => page.songs.nextPageToken,
            failed: (e) => browseOperationError(e, 'search first page'),
          );
          if (_disposed || gen != _requestGen) return;
          switch (response) {
            case BrowseItems(:final value):
              state = CloudSearchLibraryResults(
                query: query,
                result: looped ? _resumeAt(value, null) : value,
              );
            case BrowseOffline():
              state = CloudSearchOffline(query);
            case BrowseFailure(:final error):
              state = CloudSearchFailure(query, error);
          }
        case CloudSearchSurface.folder:
          final service = folderService;
          final session = ref.read(folderSessionEntriesProvider);
          var snapVersion = session.versionOf(uid);
          final (
            result: response,
            asked: _,
            :looped,
            :capped,
          ) = await readPastEmptyPages(
            read: (pageToken) => service.search(
              uid,
              query,
              filterLocal: () {
                snapVersion = session.versionOf(uid);
                return filterListedFolderEntries(
                  folders: session.foldersOf(uid),
                  files: session.filesOf(uid),
                  query: query,
                );
              },
              pageToken: pageToken,
              folderId: _folderId,
              cancel: token,
            ),
            isEmpty: (page) => page.folders.isEmpty && page.files.isEmpty,
            next: (page) => page.nextPageToken,
            failed: (e) => browseOperationError(e, 'search first page'),
          );
          if (_disposed || gen != _requestGen) return;
          switch (response) {
            case BrowseItems(:final value):
              if (value.isLocalFilter &&
                  session.versionOf(uid) != snapVersion) {
                state = _localResults(
                  uid,
                  query,
                  value.libraryFiles,
                  value.serverError,
                );
              } else {
                state = CloudSearchFolderResults(
                  query: query,
                  folders: value.folders,
                  files: value.files,
                  libraryFiles: value.libraryFiles,
                  isLocalFilter: value.isLocalFilter,
                  serverError: value.serverError,
                  nextPageToken: looped ? null : value.nextPageToken,
                  stalled: capped,
                );
              }
            case BrowseOffline():
              state = CloudSearchOffline(query);
            case BrowseFailure(:final error):
              state = CloudSearchFailure(query, error);
          }
      }
    } catch (error) {
      if (_disposed || gen != _requestGen) return;
      state = CloudSearchFailure(
        query,
        browseOperationError(error, 'search first page'),
      );
    } finally {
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
