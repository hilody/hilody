import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:logging/logging.dart';

import '../../../../database/database.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/library_keys.dart';
import '../../../domain/covers/cover_file_paths.dart';
import '../cloud_accounts_query.dart';
import 'browse_cover_cache.dart';

const _localCoverLocatorChunk = 500;
final _log = Logger('library.cloud.local_library_cover_lookup');

/// Account-scoped reader for locally imported library artwork used before
/// falling back to a remote browse cover request.
final class LocalLibraryCoverReader {
  const LocalLibraryCoverReader(this._db, this._cacheRoot);

  final AppDatabase _db;
  final String _cacheRoot;

  /// Resolves an account-scoped local library cover key and reads its cached
  /// image bytes asynchronously without issuing any network call.
  Future<Uint8List?> read({
    required String uid,
    required num cardPx,
    String? coverRef,
    String? localCoverKey,
    String? albumTitle,
    String? albumArtist,
    List<String> trackLocators = const [],
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() == true) return null;
    final coverKey = await resolveCoverKey(
      uid: uid,
      coverRef: coverRef,
      localCoverKey: localCoverKey,
      albumTitle: albumTitle,
      albumArtist: albumArtist,
      trackLocators: trackLocators,
      isCancelled: isCancelled,
    );
    if (isCancelled?.call() == true ||
        coverKey == null ||
        !isCoverKey(coverKey)) {
      return null;
    }
    try {
      final preferFull = browseCoverSize(cardPx) > 300;
      final candidates = preferFull
          ? [
              songCoverFull(_cacheRoot, coverKey),
              songCoverThumb(_cacheRoot, coverKey),
            ]
          : [
              songCoverThumb(_cacheRoot, coverKey),
              songCoverFull(_cacheRoot, coverKey),
            ];
      for (final file in candidates) {
        if (isCancelled?.call() == true) return null;
        if (await file.exists()) {
          if (isCancelled?.call() == true) return null;
          final bytes = await file.readAsBytes();
          if (isCancelled?.call() == true) return null;
          if (bytes.isNotEmpty) return bytes;
        }
      }
    } on Exception catch (e) {
      _log.fine('local library cover read failed (${e.runtimeType})');
      return null;
    }
    return null;
  }

  /// Resolves the best matching account-scoped local library `cover_key`
  /// without reading cover image files or issuing any network call.
  Future<String?> resolveCoverKey({
    required String uid,
    String? coverRef,
    String? localCoverKey,
    String? albumTitle,
    String? albumArtist,
    List<String> trackLocators = const [],
    bool Function()? isCancelled,
  }) async {
    final direct = localCoverKey;
    final hasDirect = direct != null && isCoverKey(direct);
    final hasLocators = trackLocators.isNotEmpty;
    final trimmedRef = coverRef?.trim();
    final hasCoverRef = trimmedRef != null && trimmedRef.isNotEmpty;
    final trimmedTitle = albumTitle?.trim();
    final trimmedArtist = albumArtist?.trim();
    final titleKey = trimmedTitle != null && trimmedTitle.isNotEmpty
        ? groupKey(trimmedTitle)
        : '';
    final artistKey = trimmedArtist != null && trimmedArtist.isNotEmpty
        ? groupKey(trimmedArtist)
        : '';
    final hasAlbumPair = titleKey.isNotEmpty && artistKey.isNotEmpty;

    if (!hasDirect && !hasLocators && !hasCoverRef && !hasAlbumPair) {
      return null;
    }

    final account = await CloudAccountsQuery(_db).find(uid);
    if (isCancelled?.call() == true) return null;
    if (account == null || account.source.deletedAt != null) return null;
    final sourceId = account.source.id;

    if (hasLocators) {
      final locators = <String>[];
      final seen = <String>{};
      for (final locator in trackLocators) {
        if (locator.isNotEmpty && seen.add(locator)) {
          locators.add(locator);
        }
      }
      for (
        var from = 0;
        from < locators.length;
        from += _localCoverLocatorChunk
      ) {
        if (isCancelled?.call() == true) return null;
        final end = from + _localCoverLocatorChunk > locators.length
            ? locators.length
            : from + _localCoverLocatorChunk;
        final part = locators.sublist(from, end);
        final row = await _db
            .customSelect(
              'SELECT cover_key FROM tracks '
              'WHERE source_id = ? AND cover_key IS NOT NULL '
              'AND locator IN (${List.filled(part.length, '?').join(', ')}) '
              'LIMIT 1',
              variables: [
                Variable<int>(sourceId),
                for (final locator in part) Variable<String>(locator),
              ],
              readsFrom: {_db.tracks},
            )
            .getSingleOrNull();
        if (isCancelled?.call() == true) return null;
        final key = row?.readNullable<String>('cover_key');
        if (key != null && isCoverKey(key)) return key;
      }
    }

    // After the locators: `cover_key` has no index, a locator has.
    if (hasDirect) {
      final row = await _db
          .customSelect(
            'SELECT 1 FROM tracks '
            'WHERE source_id = ? AND cover_key = ? '
            'LIMIT 1',
            variables: [Variable<int>(sourceId), Variable<String>(direct)],
            readsFrom: {_db.tracks},
          )
          .getSingleOrNull();
      if (isCancelled?.call() == true) return null;
      if (row != null) return direct;
    }

    if (hasCoverRef) {
      final row = await _db
          .customSelect(
            'SELECT t.cover_key FROM tracks t '
            'JOIN track_details td ON td.track_id = t.id '
            'WHERE t.source_id = ? AND t.cover_key IS NOT NULL '
            'AND td.cover_src = ? '
            'LIMIT 1',
            variables: [Variable<int>(sourceId), Variable<String>(trimmedRef)],
            readsFrom: {_db.tracks, _db.trackDetails},
          )
          .getSingleOrNull();
      if (isCancelled?.call() == true) return null;
      final key = row?.readNullable<String>('cover_key');
      if (key != null && isCoverKey(key)) return key;
    }

    if (hasAlbumPair) {
      final row = await _db
          .customSelect(
            'SELECT cover_key FROM tracks '
            'WHERE source_id = ? AND cover_key IS NOT NULL '
            'AND (album_title_key = ? OR album_base_title_key = ?) '
            'AND (album_artist_key = ? OR album_base_artist_key = ?) '
            'LIMIT 1',
            variables: [
              Variable<int>(sourceId),
              Variable<String>(titleKey),
              Variable<String>(titleKey),
              Variable<String>(artistKey),
              Variable<String>(artistKey),
            ],
            readsFrom: {_db.tracks},
          )
          .getSingleOrNull();
      if (isCancelled?.call() == true) return null;
      final key = row?.readNullable<String>('cover_key');
      if (key != null && isCoverKey(key)) return key;
    }

    return null;
  }
}
