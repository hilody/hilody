import 'dart:async';

import 'package:drift/drift.dart' show Variable;

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../../database/database.dart';
import '../../../../database/remote_library_folders.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import '../../../domain/cloud/browse/browse_search_filter.dart';
import '../../../domain/cloud/library_folder_cover.dart';
import '../cloud_accounts_query.dart';
import 'account_browse_runner.dart';
import 'browse_page_generations.dart';
import 'browse_session_cache.dart';

const _sqlChunk = 500;

typedef _FolderLevelKey = ({String? folderId, String? pageToken});
typedef _CachedFolderPage = ({
  int generation,
  FolderBrowsePage page,

  /// The Library folders when it was read, for a root that lists them.
  Set<String>? library,
});

typedef _ScannedTrack = ({
  String title,
  String? artist,
  int? durationMs,
  String? coverKey,
});

/// Browses a hierarchical folder tree (e.g. WebDAV) on the viewed account,
/// decorating folders with their library cover state and files with tags from
/// a single batched `tracks` lookup per level.
final class FolderBrowseService {
  FolderBrowseService({
    required this._runner,
    required this._cache,
    required this._db,
    required this._browseFor,
    required this._liveLibraryFolderKeys,
    required this._touch,
    this._songsDirectlyInFolder = false,
    this._rootIsLibrary = false,
  }) {
    _removeCacheListener = _cache.addRemovalListener(
      cacheKind,
      _onCacheEntryRemoved,
    );
  }

  static const String cacheKind = 'folder';

  /// Whether the cache key [call] is a page of the account root.
  static bool isRootPage(Object call) =>
      call is _FolderLevelKey && call.folderId == null;

  final AccountBrowseRunner _runner;
  final BrowseSessionCache _cache;
  final AppDatabase _db;
  final FutureOr<FolderCloudBrowse?> Function(String uid, CancelToken cancel)
  _browseFor;
  final FutureOr<Set<String>> Function(String uid) _liveLibraryFolderKeys;
  final FutureOr<void> Function(String uid) _touch;
  final bool _songsDirectlyInFolder;

  /// The root lists the Library folders. The source may learn of a removal
  /// later than the app, so a folder outside the Library is left out here, and
  /// a cached root is read again once the Library has a folder it had not.
  final bool _rootIsLibrary;
  late final _pages = BrowsePageGenerations<(String, String?)>(
    hasCachedPage: (list) => _cache.hasEntryWhere(
      cacheKind,
      list.$1,
      (key) => key is _FolderLevelKey && key.folderId == list.$2,
    ),
  );
  late final void Function() _removeCacheListener;

  /// Number of live `(uid, folderId)` page generations currently tracked.
  int get trackedGenerationCount => _pages.length;

  /// Releases cache removal listeners and tracked generation metadata.
  void dispose() {
    _removeCacheListener();
    _pages.clear();
  }

  /// Opens the viewed account's root directory directly (`folderId == null`).
  Future<BrowseResult<FolderBrowseLevel>> openRoot(
    String uid, {
    bool refresh = false,
    required CancelToken cancel,
  }) => level(uid, folderId: null, refresh: refresh, cancel: cancel);

  /// Lists one page of [folderId] (null = account root).
  ///
  /// [trailIds] are the ancestor folder ids the user navigated through to reach
  /// this level; [coverOf] inspects them to compute each child's library state.
  /// Touches [uid] when opening a folder (`folderId != null`, first page).
  Future<BrowseResult<FolderBrowseLevel>> level(
    String uid, {
    String? folderId,
    Iterable<String> trailIds = const [],
    String? pageToken,
    bool refresh = false,
    required CancelToken cancel,
  }) async {
    if (cancel.isCancelled) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    Set<String>? library;
    if (_rootIsLibrary && folderId == null) {
      library = await _liveLibraryFolderKeys(uid);
      if (cancel.isCancelled) {
        return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
      }
    }
    final gen = _runner.activeGenerationFor(uid);
    if (gen == null) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    if (_runner.isNeedsLogin(uid)) {
      return const BrowseFailure(SourceError(SourceErrorKind.authFailed));
    }

    final _FolderLevelKey cacheKey = (folderId: folderId, pageToken: pageToken);
    final folderGenKey = (uid, folderId);
    if (pageToken != null && _pages.isFirstPagePending(folderGenKey)) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    final shouldTouch = folderId != null && pageToken == null;
    int? reservedFirstPageGen;
    _pages.begin(folderGenKey);
    try {
      if (refresh) {
        if (pageToken == null) {
          _cache.invalidateWhere(
            cacheKind,
            uid,
            (key) => key is _FolderLevelKey && key.folderId == folderId,
          );
        } else {
          _cache.invalidate(cacheKind, uid, cacheKey);
        }
      } else {
        final currentGen = _pages[folderGenKey];
        final cached = _cache.get<_CachedFolderPage>(cacheKind, uid, cacheKey);
        if (cached != null &&
            currentGen != null &&
            cached.generation == currentGen &&
            (library == null ||
                (cached.library?.containsAll(library) ?? false))) {
          bool isSuperseded() => _pages[folderGenKey] != currentGen;
          final decorated = await _decorate(
            uid,
            cached.page,
            trailIds,
            cancel: cancel,
            generation: gen,
            libraryOnly: library != null,
            isSuperseded: isSuperseded,
          );
          if (decorated == null ||
              _isStale(uid, gen, cancel) ||
              isSuperseded()) {
            return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
          }
          if (shouldTouch) {
            await _touch(uid);
            if (_isStale(uid, gen, cancel) || isSuperseded()) {
              return const BrowseFailure(
                SourceError(SourceErrorKind.cancelled),
              );
            }
          }
          return BrowseItems(decorated);
        }
      }

      final startGen = _pages.start(folderGenKey, firstPage: pageToken == null);
      if (pageToken == null) reservedFirstPageGen = startGen;
      bool isSuperseded() => _pages[folderGenKey] != startGen;

      final result = await _runner.run<FolderBrowsePage>(
        uid,
        (token) async {
          final browse = await _browseFor(uid, token);
          final blocked = _runner.checkBeforeDispatch(uid, gen, token);
          if (blocked != null) return Err(blocked);
          if (browse == null) {
            return const Err(SourceError(SourceErrorKind.notThisProtocol));
          }
          return browse.level(folderId, pageToken: pageToken, cancel: token);
        },
        cancel: cancel,
        expectedGeneration: gen,
      );

      switch (result) {
        case BrowseItems(:final value):
          if (_isStale(uid, gen, cancel) || isSuperseded()) {
            return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
          }
          final decorated = await _decorate(
            uid,
            value,
            trailIds,
            cancel: cancel,
            generation: gen,
            libraryOnly: library != null,
            isSuperseded: isSuperseded,
          );
          if (decorated == null ||
              _isStale(uid, gen, cancel) ||
              isSuperseded()) {
            return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
          }
          // Only a listing just read: a cached one may hold an older name.
          if (_songsDirectlyInFolder) await _renameAdded(uid, decorated);
          if (pageToken == null) {
            _cache.invalidateWhere(
              cacheKind,
              uid,
              (key) => key is _FolderLevelKey && key.folderId == folderId,
            );
          }
          _cache.put<_CachedFolderPage>(cacheKind, uid, cacheKey, (
            generation: startGen,
            page: value,
            library: library,
          ));
          if (shouldTouch) {
            await _touch(uid);
            if (_isStale(uid, gen, cancel) || isSuperseded()) {
              return const BrowseFailure(
                SourceError(SourceErrorKind.cancelled),
              );
            }
          }
          return BrowseItems(decorated);
        case BrowseFailure<FolderBrowsePage>(:final error):
          return BrowseFailure(error);
        case BrowseOffline<FolderBrowsePage>():
          return const BrowseOffline();
      }
    } finally {
      _pages.end(folderGenKey, firstPageGeneration: reservedFirstPageGen);
    }
  }

  /// One page of [folderId] as the server lists it, for walking a subtree: no
  /// cache, page generation or recency touch, so the open page and the account
  /// order are left as they are.
  Future<BrowseResult<FolderBrowsePage>> listPage(
    String uid, {
    required String folderId,
    String? pageToken,
    required CancelToken cancel,
  }) => _runner.run<FolderBrowsePage>(uid, (token) async {
    final browse = await _browseFor(uid, token);
    final gen = _runner.activeGenerationFor(uid);
    if (gen == null) {
      return const Err(SourceError(SourceErrorKind.cancelled));
    }
    final blocked = _runner.checkBeforeDispatch(uid, gen, token);
    if (blocked != null) return Err(blocked);
    if (browse == null) {
      return const Err(SourceError(SourceErrorKind.notThisProtocol));
    }
    return browse.level(folderId, pageToken: pageToken, cancel: token);
  }, cancel: cancel);

  /// Resolves the folder adapter once inside the runner and either filters
  /// session entries locally (network-free) when `supportsServerSearch` is
  /// false or runs server-side folder search when supported.
  Future<BrowseResult<FolderBrowseSearchResult>> search(
    String uid,
    String query, {
    required FolderSearchHits Function() filterLocal,
    Iterable<String> trailIds = const [],
    String? pageToken,
    required CancelToken cancel,
  }) async {
    if (cancel.isCancelled) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    final gen = _runner.activeGenerationFor(uid);
    if (gen == null) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    if (_runner.isNeedsLogin(uid)) {
      return const BrowseFailure(SourceError(SourceErrorKind.authFailed));
    }

    final result = await _runner
        .run<({FolderBrowsePage? page, FolderSearchHits? local})>(
          uid,
          (token) async {
            final browse = await _browseFor(uid, token);
            final localBlocked = _runner.checkBeforeDispatch(
              uid,
              gen,
              token,
              requireOnline: false,
            );
            if (localBlocked != null) return Err(localBlocked);
            if (browse == null) {
              return const Err(SourceError(SourceErrorKind.notThisProtocol));
            }
            if (!browse.supportsServerSearch) {
              return Ok((page: null, local: filterLocal()));
            }
            final remoteBlocked = _runner.checkBeforeDispatch(uid, gen, token);
            if (remoteBlocked != null) return Err(remoteBlocked);
            final pageResult = await browse.searchFolders(
              query,
              pageToken: pageToken,
              cancel: token,
            );
            return switch (pageResult) {
              Ok(:final value) => Ok((page: value, local: null)),
              Err(:final error) => Err(error),
            };
          },
          cancel: cancel,
          expectedGeneration: gen,
          requireOnline: false,
          reachedServer: (value) => value.page != null,
        );

    switch (result) {
      case BrowseItems(:final value):
        if (_isStale(uid, gen, cancel)) {
          return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
        }
        final local = value.local;
        if (local != null) {
          return BrowseItems(
            FolderBrowseSearchResult(
              folders: local.folders,
              files: local.files,
              isLocalFilter: true,
            ),
          );
        }
        final decorated = await _decorate(
          uid,
          value.page!,
          trailIds,
          cancel: cancel,
          generation: gen,
        );
        if (decorated == null || _isStale(uid, gen, cancel)) {
          return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
        }
        return BrowseItems(
          FolderBrowseSearchResult(
            folders: decorated.folders,
            files: decorated.files,
            isLocalFilter: false,
            nextPageToken: decorated.nextPageToken,
          ),
        );
      case BrowseFailure(:final error):
        return BrowseFailure(error);
      case BrowseOffline():
        return const BrowseOffline();
    }
  }

  /// Runs server-side folder search when the account supports it.
  Future<BrowseResult<FolderBrowseLevel>> searchServer(
    String uid,
    String query, {
    Iterable<String> trailIds = const [],
    String? pageToken,
    required CancelToken cancel,
  }) async {
    if (cancel.isCancelled) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    final gen = _runner.activeGenerationFor(uid);
    if (gen == null) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    if (_runner.isNeedsLogin(uid)) {
      return const BrowseFailure(SourceError(SourceErrorKind.authFailed));
    }

    final result = await _runner.run<FolderBrowsePage>(
      uid,
      (token) async {
        final browse = await _browseFor(uid, token);
        final blocked = _runner.checkBeforeDispatch(uid, gen, token);
        if (blocked != null) return Err(blocked);
        if (browse == null) {
          return const Err(SourceError(SourceErrorKind.notThisProtocol));
        }
        if (!browse.supportsServerSearch) {
          return const Ok(FolderBrowsePage(folders: [], files: []));
        }
        return browse.searchFolders(query, pageToken: pageToken, cancel: token);
      },
      cancel: cancel,
      expectedGeneration: gen,
    );

    switch (result) {
      case BrowseItems(:final value):
        final decorated = await _decorate(
          uid,
          value,
          trailIds,
          cancel: cancel,
          generation: gen,
        );
        if (decorated == null || _isStale(uid, gen, cancel)) {
          return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
        }
        return BrowseItems(decorated);
      case BrowseFailure<FolderBrowsePage>(:final error):
        return BrowseFailure(error);
      case BrowseOffline<FolderBrowsePage>():
        return const BrowseOffline();
    }
  }

  /// A library folder the server lists under another name takes it.
  Future<void> _renameAdded(String uid, FolderBrowseLevel level) async {
    final added = [
      for (final f in level.folders)
        if (f.cover is InLibrary) f.folder,
    ];
    if (added.isEmpty) return;
    final account = await CloudAccountsQuery(_db).find(uid);
    if (account == null || account.source.deletedAt != null) return;
    for (final folder in added) {
      await renameRemoteLibraryFolder(
        _db,
        account.source.id,
        folder.id,
        folder.name,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
  }

  bool _isStale(String uid, int generation, CancelToken cancel) =>
      cancel.isCancelled || !_runner.isActive(uid, generation);

  void _onCacheEntryRemoved(String uid, Object call) {
    if (call is _FolderLevelKey) {
      _pages.prune((uid, call.folderId));
    }
  }

  Future<FolderBrowseLevel?> _decorate(
    String uid,
    FolderBrowsePage page,
    Iterable<String> trailIds, {
    required CancelToken cancel,
    required int generation,
    bool libraryOnly = false,
    bool Function()? isSuperseded,
  }) async {
    bool aborted() =>
        _isStale(uid, generation, cancel) || (isSuperseded?.call() ?? false);
    if (aborted()) return null;
    final liveKeys = page.folders.isEmpty
        ? const <String>{}
        : await _liveLibraryFolderKeys(uid);
    if (aborted()) return null;
    final folders = [
      for (final folder in page.folders)
        if (coverOf(liveKeys, folder.id, trailIds) case final cover
            when !libraryOnly || cover is! NoCover)
          BrowsedFolder(folder: folder, cover: cover),
    ];
    final scanned = await _readScannedTracks(
      uid,
      page.files,
      cancel: cancel,
      generation: generation,
      isSuperseded: isSuperseded,
    );
    if (scanned == null || aborted()) return null;
    final files = [
      for (final item in page.files)
        _toBrowsedFile(item, scanned[item.locator]),
    ];
    return FolderBrowseLevel(
      folders: folders,
      files: files,
      nextPageToken: page.nextPageToken,
    );
  }

  Future<Map<String, _ScannedTrack>?> _readScannedTracks(
    String uid,
    List<CloudSongItem> files, {
    required CancelToken cancel,
    required int generation,
    bool Function()? isSuperseded,
  }) async {
    bool aborted() =>
        _isStale(uid, generation, cancel) || (isSuperseded?.call() ?? false);
    if (files.isEmpty) return const {};
    if (aborted()) return null;
    final account = await CloudAccountsQuery(_db).find(uid);
    if (aborted()) return null;
    if (account == null || account.source.deletedAt != null) return const {};
    final sourceId = account.source.id;

    final locators = <String>[];
    final seen = <String>{};
    for (final file in files) {
      if (seen.add(file.locator)) locators.add(file.locator);
    }

    final out = <String, _ScannedTrack>{};
    for (var from = 0; from < locators.length; from += _sqlChunk) {
      if (aborted()) return null;
      final end = from + _sqlChunk > locators.length
          ? locators.length
          : from + _sqlChunk;
      final part = locators.sublist(from, end);
      final rows = await _db
          .customSelect(
            'SELECT locator, title, artist, duration_ms, cover_key '
            'FROM tracks '
            'WHERE source_id = ? AND tags_version > 0 '
            'AND locator IN (${List.filled(part.length, '?').join(', ')})',
            variables: [
              Variable<int>(sourceId),
              for (final locator in part) Variable<String>(locator),
            ],
            readsFrom: {_db.tracks},
          )
          .get();
      if (aborted()) return null;
      for (final row in rows) {
        out[row.read<String>('locator')] = (
          title: row.read<String>('title'),
          artist: row.readNullable<String>('artist'),
          durationMs: row.readNullable<int>('duration_ms'),
          coverKey: row.readNullable<String>('cover_key'),
        );
      }
    }
    return out;
  }

  BrowsedFile _toBrowsedFile(CloudSongItem item, _ScannedTrack? scanned) {
    final path = item.relPath.isEmpty ? item.locator : item.relPath;
    final stem = fileStemOf(path);
    if (scanned != null) {
      final title = scanned.title.trim().isNotEmpty ? scanned.title : stem;
      return BrowsedFile(
        item: item,
        title: title,
        artist: scanned.artist,
        durationMs: scanned.durationMs,
        coverKey: scanned.coverKey,
        hasReadTags: true,
      );
    }
    return BrowsedFile(item: item, title: stem);
  }
}
