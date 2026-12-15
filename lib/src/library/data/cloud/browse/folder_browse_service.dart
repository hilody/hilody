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
import '../../../domain/cloud/library_folder_cover.dart';
import '../cloud_accounts_query.dart';
import 'account_browse_runner.dart';
import 'browse_session_cache.dart';

const _sqlChunk = 500;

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
  final FutureOr<FolderCloudBrowse?> Function(String uid) _browseFor;
  final FutureOr<Set<String>> Function(String uid) _liveLibraryFolderKeys;
  final FutureOr<void> Function(String uid) _touch;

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
    _runner.setViewedAccount(uid);
    if (_runner.isNeedsLogin(uid)) {
      return const BrowseFailure(SourceError(SourceErrorKind.authFailed));
    }

    final cacheKey = 'level:${folderId ?? ''}:${pageToken ?? ''}';
    if (refresh) {
      _cache.invalidate(cacheKind, uid, cacheKey);
    }

    final shouldTouch = folderId != null && pageToken == null;
    final cached = _cache.get<FolderBrowsePage>(cacheKind, uid, cacheKey);
    if (cached != null) {
      final decorated = await _decorate(uid, cached, trailIds);
      if (shouldTouch) await _touch(uid);
      return BrowseItems(decorated);
    }

    final result = await _runner.run<FolderBrowsePage>(uid, (token) async {
      final browse = await _browseFor(uid);
      if (browse == null) {
        return const Err(SourceError(SourceErrorKind.notThisProtocol));
      }
      return browse.level(folderId, pageToken: pageToken, cancel: token);
    }, cancel: cancel);

    switch (result) {
      case BrowseItems(:final value):
        _cache.put(cacheKind, uid, cacheKey, value);
        final decorated = await _decorate(uid, value, trailIds);
        if (shouldTouch) await _touch(uid);
        return BrowseItems(decorated);
      case BrowseFailure<FolderBrowsePage>(:final error):
        return BrowseFailure(error);
      case BrowseOffline<FolderBrowsePage>():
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
    final result = await _runner.run<FolderBrowsePage>(uid, (token) async {
      final browse = await _browseFor(uid);
      if (browse == null) {
        return const Err(SourceError(SourceErrorKind.notThisProtocol));
      }
      if (!browse.supportsServerSearch) {
        return const Ok(FolderBrowsePage(folders: [], files: []));
      }
      return browse.searchFolders(query, pageToken: pageToken, cancel: token);
    }, cancel: cancel);

    switch (result) {
      case BrowseItems(:final value):
        return BrowseItems(await _decorate(uid, value, trailIds));
      case BrowseFailure<FolderBrowsePage>(:final error):
        return BrowseFailure(error);
      case BrowseOffline<FolderBrowsePage>():
        return const BrowseOffline();
    }
  }

  Future<FolderBrowseLevel> _decorate(
    String uid,
    FolderBrowsePage page,
    Iterable<String> trailIds,
  ) async {
    final liveKeys = page.folders.isEmpty
        ? const <String>{}
        : await _liveLibraryFolderKeys(uid);
    final folders = [
      for (final folder in page.folders)
        BrowsedFolder(
          folder: folder,
          cover: coverOf(liveKeys, folder.id, trailIds),
        ),
    ];
    final scanned = await _readScannedTracks(uid, page.files);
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

  Future<Map<String, _ScannedTrack>> _readScannedTracks(
    String uid,
    List<CloudSongItem> files,
  ) async {
    if (files.isEmpty) return const {};
    final account = await CloudAccountsQuery(_db).find(uid);
    if (account == null || account.source.deletedAt != null) return const {};
    final sourceId = account.source.id;

    final locators = <String>[];
    final seen = <String>{};
    for (final file in files) {
      if (seen.add(file.locator)) locators.add(file.locator);
    }

    final out = <String, _ScannedTrack>{};
    for (var from = 0; from < locators.length; from += _sqlChunk) {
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
