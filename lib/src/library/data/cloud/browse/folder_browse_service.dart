import 'dart:async';

import 'package:drift/drift.dart' show Variable;

import '../../../../database/database.dart';
import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/path/posix_path.dart';
import '../../../../foundation/result.dart';
import '../../../../storage/domain/cloud/browse/browse_page.dart';
import '../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../../storage/domain/cloud/browse/folder_cloud_browse.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import '../../../domain/cloud/browse/browse_search_filter.dart';
import '../../../domain/cloud/library_folder_cover.dart';
import '../cloud_accounts_query.dart';
import 'account_browse_runner.dart';
import 'browse_session_cache.dart';

const _sqlChunk = 500;

typedef _FolderLevelKey = ({String? folderId, String? pageToken});
typedef _CachedFolderPage = ({int generation, FolderBrowsePage page});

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
  });

  static const String cacheKind = 'folder';

  final AccountBrowseRunner _runner;
  final BrowseSessionCache _cache;
  final AppDatabase _db;
  final FutureOr<FolderCloudBrowse?> Function(String uid, CancelToken cancel)
  _browseFor;
  final FutureOr<Set<String>> Function(String uid) _liveLibraryFolderKeys;
  final FutureOr<void> Function(String uid) _touch;
  final _folderGenerations = <(String, String?), int>{};
  int _nextPageGen = 0;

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
    final gen = _runner.activeGenerationFor(uid);
    if (gen == null) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    if (_runner.isNeedsLogin(uid)) {
      return const BrowseFailure(SourceError(SourceErrorKind.authFailed));
    }

    final _FolderLevelKey cacheKey = (folderId: folderId, pageToken: pageToken);
    final folderGenKey = (uid, folderId);
    if (refresh) {
      if (pageToken == null) {
        _cache.invalidateWhere(
          cacheKind,
          uid,
          (key) => key is _FolderLevelKey && key.folderId == folderId,
        );
        _folderGenerations[folderGenKey] = ++_nextPageGen;
      } else {
        _cache.invalidate(cacheKind, uid, cacheKey);
      }
    }

    final shouldTouch = folderId != null && pageToken == null;
    final currentGen = _folderGenerations[folderGenKey];
    final cached = _cache.get<_CachedFolderPage>(cacheKind, uid, cacheKey);
    if (cached != null &&
        currentGen != null &&
        cached.generation == currentGen) {
      final decorated = await _decorate(
        uid,
        cached.page,
        trailIds,
        cancel: cancel,
        generation: gen,
      );
      if (decorated == null || _isStale(uid, gen, cancel)) {
        return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
      }
      if (shouldTouch) {
        await _touch(uid);
        if (_isStale(uid, gen, cancel)) {
          return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
        }
      }
      return BrowseItems(decorated);
    }

    final startGen = pageToken == null
        ? null
        : _folderGenerations.putIfAbsent(folderGenKey, () => ++_nextPageGen);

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
        if (_isStale(uid, gen, cancel)) {
          return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
        }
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
        if (pageToken == null) {
          final pageGen = ++_nextPageGen;
          _folderGenerations[folderGenKey] = pageGen;
          _cache.invalidateWhere(
            cacheKind,
            uid,
            (key) => key is _FolderLevelKey && key.folderId == folderId,
          );
          _cache.put<_CachedFolderPage>(cacheKind, uid, cacheKey, (
            generation: pageGen,
            page: value,
          ));
        } else if (_folderGenerations[folderGenKey] == startGen) {
          _cache.put<_CachedFolderPage>(cacheKind, uid, cacheKey, (
            generation: startGen!,
            page: value,
          ));
        }
        if (shouldTouch) {
          await _touch(uid);
          if (_isStale(uid, gen, cancel)) {
            return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
          }
        }
        return BrowseItems(decorated);
      case BrowseFailure<FolderBrowsePage>(:final error):
        return BrowseFailure(error);
      case BrowseOffline<FolderBrowsePage>():
        return const BrowseOffline();
    }
  }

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

  bool _isStale(String uid, int generation, CancelToken cancel) =>
      cancel.isCancelled || !_runner.isActive(uid, generation);

  Future<FolderBrowseLevel?> _decorate(
    String uid,
    FolderBrowsePage page,
    Iterable<String> trailIds, {
    required CancelToken cancel,
    required int generation,
  }) async {
    if (_isStale(uid, generation, cancel)) return null;
    final liveKeys = page.folders.isEmpty
        ? const <String>{}
        : await _liveLibraryFolderKeys(uid);
    if (_isStale(uid, generation, cancel)) return null;
    final folders = [
      for (final folder in page.folders)
        BrowsedFolder(
          folder: folder,
          cover: coverOf(liveKeys, folder.id, trailIds),
        ),
    ];
    final scanned = await _readScannedTracks(
      uid,
      page.files,
      cancel: cancel,
      generation: generation,
    );
    if (scanned == null || _isStale(uid, generation, cancel)) return null;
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
  }) async {
    if (files.isEmpty) return const {};
    if (_isStale(uid, generation, cancel)) return null;
    final account = await CloudAccountsQuery(_db).find(uid);
    if (_isStale(uid, generation, cancel)) return null;
    if (account == null || account.source.deletedAt != null) return const {};
    final sourceId = account.source.id;

    final locators = <String>[];
    final seen = <String>{};
    for (final file in files) {
      if (seen.add(file.locator)) locators.add(file.locator);
    }

    final out = <String, _ScannedTrack>{};
    for (var from = 0; from < locators.length; from += _sqlChunk) {
      if (_isStale(uid, generation, cancel)) return null;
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
      if (_isStale(uid, generation, cancel)) return null;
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
