import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show QueryRow, TableUpdateQuery, Variable;

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../../database/database.dart';
import '../../../../database/exclusion_sql.dart';
import '../../../../database/remote_library_folders.dart';
import '../../../../media/domain/library_keys.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import '../../../domain/cloud/browse/browse_search_filter.dart';
import '../../../domain/cloud/library_folder_cover.dart';
import '../../../domain/cloud/paged_listing.dart';
import '../../browse/scope_sql.dart';
import '../../browse/song_ids_query.dart';
import '../cloud_accounts_query.dart';
import 'account_browse_runner.dart';
import 'browse_page_generations.dart';
import 'browse_session_cache.dart';
import 'browse_track_writer.dart' show hasWrongLength;

const _sqlChunk = 500;
const _libraryPageRows = 200;

/// Starts the page token of a list read from the Library, so that one list is
/// never read partly from there and partly from the source.
const _libraryToken = 'lib:';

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
  bool hasReadTags,
  bool wrongLength,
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
    Set<(String, String)>? listed,
  }) : _listed = listed ?? {} {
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

  /// Folders listed from `tracks`. They stay so while in the Library: a scan
  /// that runs or fails marks its folders unfinished, and their rows are still
  /// there.
  final _fromLibrary = <(String, String)>{};

  /// Folders the source has listed: proof that the account can see the songs
  /// `tracks` knows in them, so search finds those too.
  // shortcut: not kept across a restart; store it if search has to find unsaved
  // songs before their folder is opened again.
  final Set<(String, String)> _listed;

  /// Whether [folderId] is listed from the Library and not by the source.
  bool listsFromLibrary(String uid, String folderId) =>
      _fromLibrary.contains((uid, folderId));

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
      final live = library = await _liveLibraryFolderKeys(uid);
      // Added again, a folder has to be listed whole again.
      _fromLibrary.removeWhere((f) => f.$1 == uid && !live.contains(f.$2));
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

    if (_rootIsLibrary && folderId != null) {
      final stored = await _libraryPage(uid, folderId, pageToken);
      if (_isStale(uid, gen, cancel)) {
        return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
      }
      if (stored != null) {
        _fromLibrary.add((uid, folderId));
        final decorated = await _decorate(
          uid,
          stored,
          trailIds,
          cancel: cancel,
          generation: gen,
        );
        if (decorated != null && pageToken == null) await _touch(uid);
        if (decorated == null || _isStale(uid, gen, cancel)) {
          return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
        }
        return BrowseItems(decorated);
      }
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
          // A call dropped since it was sent proves nothing any more.
          if (folderId != null && !_isStale(uid, gen, cancel)) {
            _listed.add((uid, folderId));
          }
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
          if (_songsDirectlyInFolder) {
            await _renameAdded(uid, decorated);
            if (_isStale(uid, gen, cancel) || isSuperseded()) {
              return const BrowseFailure(
                SourceError(SourceErrorKind.cancelled),
              );
            }
          }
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
          if (error.kind == SourceErrorKind.notFound ||
              error.kind == SourceErrorKind.authFailed) {
            _listed.remove((uid, folderId));
          }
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
  }) async {
    final stored = _rootIsLibrary
        ? await _libraryPage(uid, folderId, pageToken)
        : null;
    if (stored != null) {
      return _runner.run<FolderBrowsePage>(
        uid,
        (_) async => Ok(stored),
        cancel: cancel,
        requireOnline: false,
      );
    }
    return _runner.run<FolderBrowsePage>(uid, (token) async {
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
  }

  /// One page of [folderId] from `tracks`, newest first, or null when the
  /// source has to be asked: the folder is not in the Library, no scan has
  /// listed all of it, or [pageToken] is one of the source's.
  Future<FolderBrowsePage?> _libraryPage(
    String uid,
    String folderId,
    String? pageToken,
  ) async {
    if (pageToken != null && !pageToken.startsWith(_libraryToken)) {
      return null;
    }
    final account = await CloudAccountsQuery(_db).find(uid);
    if (account == null || account.source.deletedAt != null) return null;
    if (pageToken == null) {
      if (!(await _liveLibraryFolderKeys(uid)).contains(folderId)) {
        _fromLibrary.remove((uid, folderId));
        return null;
      }
      // A checkpoint outside the unfinished folders of the last pass.
      if (!listsFromLibrary(uid, folderId) &&
          readCursor(
                account.mount.scanCursor,
                LibraryFolders([folderId]),
              )?.folders.containsKey(folderId) !=
              true) {
        return null;
      }
    }
    final after = pageToken == null
        ? null
        : jsonDecode(pageToken.substring(_libraryToken.length)) as List;
    final scope = libraryFolderTracks(account.source.id, folderId);
    final rows = await _db
        .customSelect(
          // The number after the folder key orders posts of one second.
          'SELECT locator, revision, size_bytes, '
          'IFNULL(mtime_ms, 0) AS posted, '
          'CAST(substr(locator, length(?) + 2) AS INTEGER) AS number '
          "FROM tracks WHERE ${scope.sql} AND status <> 'missing' "
          '${after == null ? '' : 'AND (posted, number, locator) < (?, ?, ?) '}'
          'ORDER BY posted DESC, number DESC, locator DESC LIMIT ?',
          variables: [
            Variable<String>(folderId),
            for (final arg in scope.args) Variable(arg),
            if (after != null) ...[
              Variable<int>(after[0] as int),
              Variable<int>(after[1] as int),
              Variable<String>(after[2] as String),
            ],
            const Variable<int>(_libraryPageRows + 1),
          ],
          readsFrom: {_db.tracks},
        )
        .get();
    final shown = rows.take(_libraryPageRows).toList();
    return FolderBrowsePage(
      folders: const [],
      files: [for (final row in shown) _libraryItem(uid, row)],
      nextPageToken: rows.length == shown.length
          ? null
          : '$_libraryToken${jsonEncode([shown.last.read<int>('posted'), shown.last.read<int>('number'), shown.last.read<String>('locator')])}',
    );
  }

  /// Resolves the folder adapter once inside the runner and either searches on
  /// the device (network-free: session entries, the account's Library songs
  /// and the known songs of listed folders) when `supportsServerSearch` is
  /// false, or runs server-side folder search when supported, in [folderId]
  /// only when one is given.
  ///
  /// The first page of a server search also holds what the device already
  /// knows, and is only that when the server cannot be reached.
  Future<BrowseResult<FolderBrowseSearchResult>> search(
    String uid,
    String query, {
    required FolderSearchHits Function() filterLocal,
    Iterable<String> trailIds = const [],
    String? pageToken,
    String? folderId,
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

    var searches = false;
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
            searches = true;
            final remoteBlocked = _runner.checkBeforeDispatch(uid, gen, token);
            if (remoteBlocked != null) return Err(remoteBlocked);
            final pageResult = await _serverSearch(
              browse,
              query,
              folderId: folderId,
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
          final library = await _searchLibrary(uid, query, cancel);
          if (_isStale(uid, gen, cancel)) {
            return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
          }
          return BrowseItems(
            FolderBrowseSearchResult(
              folders: local.folders,
              files: withLibraryHits(local.files, library),
              libraryFiles: library,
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
        var folders = decorated.folders;
        var files = decorated.files;
        if (pageToken == null) {
          final known = await _known(uid, query, folderId, filterLocal, cancel);
          if (_isStale(uid, gen, cancel)) {
            return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
          }
          final named = {for (final f in known.folders) f.folder.id};
          folders = [
            ...known.folders,
            for (final f in folders)
              if (!named.contains(f.folder.id)) f,
          ];
          files = withLibraryHits(files, known.files);
        }
        return BrowseItems(
          FolderBrowseSearchResult(
            folders: folders,
            files: files,
            isLocalFilter: false,
            nextPageToken: decorated.nextPageToken,
          ),
        );
      case BrowseFailure() || BrowseOffline():
        final error = switch (result) {
          BrowseFailure(:final error) => error,
          _ => const SourceError(SourceErrorKind.unreachable),
        };
        if (searches &&
            pageToken == null &&
            !error.loginStoreUnavailable &&
            (error.kind == SourceErrorKind.unreachable ||
                error.kind == SourceErrorKind.timeout)) {
          final known = await _known(uid, query, folderId, filterLocal, cancel);
          if (_isStale(uid, gen, cancel)) {
            return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
          }
          if (known.folders.isNotEmpty || known.files.isNotEmpty) {
            return BrowseItems(
              FolderBrowseSearchResult(
                folders: known.folders,
                files: known.files,
                libraryFiles: known.library,
                isLocalFilter: true,
                serverError: error,
              ),
            );
          }
        }
        return result is BrowseOffline
            ? const BrowseOffline()
            : BrowseFailure(error);
    }
  }

  /// What the device knows of [query]: the entries listed in the session and
  /// the songs of the Library, in [folderId] only when one is given.
  Future<
    ({
      List<BrowsedFolder> folders,
      List<BrowsedFile> files,
      List<BrowsedFile> library,
    })
  >
  _known(
    String uid,
    String query,
    String? folderId,
    FolderSearchHits Function() filterLocal,
    CancelToken cancel,
  ) async {
    final listed = filterLocal();
    final local = folderId == null ? listed : hitsInFolder(listed, folderId);
    final library = await _searchLibrary(
      uid,
      query,
      cancel,
      folderId: folderId,
    );
    return (
      folders: local.folders,
      files: withLibraryHits(local.files, library),
      library: library,
    );
  }

  Future<Result<FolderBrowsePage, SourceError>> _serverSearch(
    FolderCloudBrowse browse,
    String query, {
    required String? folderId,
    required String? pageToken,
    required CancelToken cancel,
  }) {
    if (browse case final FolderScopedSearch scoped when folderId != null) {
      return scoped.searchInFolder(
        folderId,
        query,
        pageToken: pageToken,
        cancel: cancel,
      );
    }
    return browse.searchFolders(query, pageToken: pageToken, cancel: cancel);
  }

  Future<List<BrowsedFile>> _searchLibrary(
    String uid,
    String query,
    CancelToken cancel, {
    String? folderId,
  }) async {
    final account = await CloudAccountsQuery(_db).find(uid);
    if (account == null || account.source.deletedAt != null) return const [];
    if (cancel.isCancelled) return const [];
    if (searchForm(query).trim().isEmpty) return const [];
    // The Library songs, and those `tracks` knows in a folder the source has
    // listed, less the ones removed by the user or gone from the source.
    final ranges = [
      for (final (owner, folder) in _listed)
        if (owner == uid) ?folderLocatorRange(folder),
    ];
    var shown = "(${localFileWhere('t')} AND t.rel_path <> '')";
    if (ranges.isNotEmpty) {
      final within = List.filled(
        ranges.length,
        '(t.locator >= ? AND t.locator < ?)',
      ).join(' OR ');
      shown =
          "($shown OR (t.status <> 'missing' "
          "AND t.scan_error IS NOT 'cloud_gone' AND t.excluded_at IS NULL "
          'AND t.dup_hidden = 0 '
          "AND NOT ${liveExclusionCovers('t.source_id', 't.locator')} "
          'AND ($within)))';
    }
    final where = SqlWhere()
      ..add('t.source_id = ?', [Variable<int>(account.source.id)])
      ..add(shown, [
        for (final range in ranges) ...[
          Variable<String>(range.from),
          Variable<String>(range.to),
        ],
      ]);
    addSongTextFilter(where, query);
    // Narrowed here, so that the limit counts songs of the folder only.
    if (folderId != null) {
      if (folderLocatorRange(folderId) case final range?) {
        where.add('t.locator >= ? AND t.locator < ?', [
          Variable<String>(range.from),
          Variable<String>(range.to),
        ]);
      }
    }
    // shortcut: at most 500 songs; page when someone needs more.
    final rows = await _db
        .customSelect(
          'SELECT t.locator, t.revision, t.size_bytes, t.tags_version, '
          't.title, t.artist, t.duration_ms, t.cover_key, t.status, '
          't.in_library, t.bitrate FROM tracks t '
          'WHERE ${where.sql} '
          'ORDER BY t.mtime_ms DESC, t.locator DESC LIMIT 500',
          variables: where.vars,
          readsFrom: {_db.tracks},
        )
        .get();
    return [
      for (final row in rows)
        _toBrowsedFile(_libraryItem(uid, row), _scannedTrack(row)),
    ];
  }

  /// A write to `tracks`, after which [changedRows] may answer.
  Stream<void> get trackWrites =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.tracks));

  /// Those of [files] whose row in `tracks` now says something else, by
  /// locator. Reads the database only.
  Future<Map<String, BrowsedFile>> changedRows(
    String uid,
    List<BrowsedFile> files,
  ) async {
    final generation = _runner.activeGenerationFor(uid);
    if (generation == null || files.isEmpty) return const {};
    final scanned = await _readScannedTracks(
      uid,
      [for (final file in files) file.item],
      cancel: CancelToken(),
      generation: generation,
    );
    if (scanned == null) return const {};
    final changed = <String, BrowsedFile>{};
    for (final old in files) {
      final row = scanned[old.item.locator];
      if (row == null) continue;
      final now = _toBrowsedFile(old.item, row);
      if (now.title != old.title ||
          now.artist != old.artist ||
          now.durationMs != old.durationMs ||
          now.coverKey != old.coverKey ||
          now.hasReadTags != old.hasReadTags) {
        changed[old.item.locator] = now;
      }
    }
    return changed;
  }

  /// Runs server-side folder search when the account supports it.
  Future<BrowseResult<FolderBrowseLevel>> searchServer(
    String uid,
    String query, {
    Iterable<String> trailIds = const [],
    String? pageToken,
    String? folderId,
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
        return _serverSearch(
          browse,
          query,
          folderId: folderId,
          pageToken: pageToken,
          cancel: token,
        );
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
            'SELECT locator, tags_version, title, artist, duration_ms, '
            'cover_key, status, in_library, bitrate FROM tracks '
            'WHERE source_id = ? '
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
        out[row.read<String>('locator')] = _scannedTrack(row);
      }
    }
    return out;
  }
}

/// A row of `tracks` as a song of [uid], as a list read from the Library has it.
CloudSongItem _libraryItem(String uid, QueryRow row) => CloudSongItem(
  accountUid: uid,
  locator: row.read<String>('locator'),
  relPath: '',
  revision: row.readNullable<String>('revision'),
  sizeBytes: row.readNullable<int>('size_bytes'),
);

_ScannedTrack _scannedTrack(QueryRow row) => (
  title: row.read<String>('title'),
  artist: row.readNullable<String>('artist'),
  durationMs: row.readNullable<int>('duration_ms'),
  coverKey: row.readNullable<String>('cover_key'),
  hasReadTags: row.read<int>('tags_version') > 0,
  wrongLength: hasWrongLength(row),
);

BrowsedFile _toBrowsedFile(CloudSongItem item, _ScannedTrack? scanned) {
  final path = item.relPath.isEmpty ? item.locator : item.relPath;
  final stem = fileStemOf(path);
  if (scanned != null) {
    final title = scanned.title.trim().isNotEmpty ? scanned.title : stem;
    return BrowsedFile(
      item: item,
      title: title,
      artist: scanned.artist,
      durationMs: scanned.wrongLength
          ? item.listedDuration?.inMilliseconds
          : scanned.durationMs,
      coverKey: scanned.coverKey,
      hasReadTags: scanned.hasReadTags,
    );
  }
  // No row: what the listing says of the file, else its name.
  return BrowsedFile(
    item: item,
    title: item.listedTitle ?? stem,
    artist: item.listedArtist,
    durationMs: item.listedDuration?.inMilliseconds,
  );
}
