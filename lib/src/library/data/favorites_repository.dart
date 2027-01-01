import 'package:drift/drift.dart';

import '../../foundation/undo_break.dart';

import 'package:flutter/foundation.dart' show setEquals;

import '../../database/database.dart';
import '../../media/domain/track_id.dart';
import '../domain/favorites.dart';
import 'playlists/favorite_entries.dart';
import 'playlists/playlist_sql.dart';

const _chunk = 500;

class FavoritesRepository implements FavoritesController {
  FavoritesRepository(this._db, {int Function()? now})
    : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AppDatabase _db;
  final int Function() _now;

  /// Ids of every favorite track, live. One query for the whole set.
  Stream<Set<TrackId>> watchIds() => _db
      .customSelect(
        'SELECT e.track_id FROM playlist_entries e '
        'JOIN playlists p ON p.id = e.playlist_id '
        'WHERE p.uid = ? AND p.deleted_at IS NULL AND e.deleted_at IS NULL',
        variables: [Variable.withString(favoritesPlaylistUid)],
        readsFrom: {_db.playlistEntries, _db.playlists},
      )
      .watch()
      .map((rows) => {for (final r in rows) TrackId(r.read<int>('track_id'))})
      .distinct(setEquals);

  @override
  Future<void> setFavorite(List<TrackId> tracks, bool favorite) {
    final ids = {for (final t in tracks) t.value}.toList();
    if (ids.isEmpty) return Future.value();
    return _db.transaction(() async {
      if (favorite) {
        await _add(ids);
      } else {
        await _remove(ids);
      }
    });
  }

  @override
  Future<List<TrackId>> removeFavorites(List<TrackId> tracks) {
    final ids = {for (final t in tracks) t.value}.toList();
    if (ids.isEmpty) return Future.value(const []);
    return _db.transaction(() => _remove(ids));
  }

  @override
  Future<void> toggle(TrackId track) => _db.transaction(() async {
    final live = await _liveFavorites([track.value]);
    await (live.isEmpty ? _add([track.value]) : _remove([track.value]));
  });

  Future<List<TrackId>> _remove(List<int> ids) async {
    final live = await _liveFavorites(ids);
    if (live.isEmpty) return const [];
    final removedIds = [
      for (final id in ids)
        if (live.contains(id)) id,
    ];
    await for (final chunk in _chunks(removedIds)) {
      final now = _now();
      await writeNotifyingOnChange(
        _db,
        'UPDATE playlist_entries SET deleted_at = ?, updated_at = ? '
        'WHERE track_id IN (${_marks(chunk)}) AND deleted_at IS NULL '
        'AND ${undoBreak == 14 ? '0' : keptForWaitingHeart}',
        [
          Variable.withInt(now),
          Variable.withInt(now),
          for (final id in chunk) Variable.withInt(id),
        ],
        {_db.playlistEntries},
        UpdateKind.update,
      );
      await _db.customUpdate(
        'DELETE FROM playlist_entries WHERE track_id IN '
        '(${_marks(chunk)}) AND deleted_at IS NULL AND playlist_id IN '
        '(SELECT id FROM playlists WHERE uid = ? AND deleted_at IS NULL)',
        variables: [
          for (final id in chunk) Variable.withInt(id),
          Variable.withString(favoritesPlaylistUid),
        ],
        updates: {_db.playlistEntries},
        updateKind: UpdateKind.delete,
      );
    }
    // Same strictly-increasing rule as every other playlist write.
    await _db.customUpdate(
      'UPDATE playlists SET updated_at = MAX(?, updated_at + 1) '
      'WHERE uid = ?',
      variables: [
        Variable.withInt(_now()),
        Variable.withString(favoritesPlaylistUid),
      ],
      updates: {_db.playlists},
      updateKind: UpdateKind.update,
    );
    return [for (final id in removedIds) TrackId(id)];
  }

  Future<void> _add(List<int> ids) =>
      appendFavoriteEntries(_db, ids, _now()).then((_) {});

  Future<Set<int>> _liveFavorites(List<int> ids) async {
    final out = <int>{};
    await for (final chunk in _chunks(ids)) {
      final rows = await _db
          .customSelect(
            'SELECT e.track_id FROM playlist_entries e '
            'JOIN playlists p ON p.id = e.playlist_id '
            'WHERE p.uid = ? AND p.deleted_at IS NULL AND e.deleted_at IS NULL '
            'AND e.track_id IN (${_marks(chunk)})',
            variables: [
              Variable.withString(favoritesPlaylistUid),
              for (final id in chunk) Variable.withInt(id),
            ],
          )
          .get();
      out.addAll(rows.map((r) => r.read<int>('track_id')));
    }
    return out;
  }
}

/// Chunks of at most [_chunk] ids; yields to the event loop between chunks.
Stream<List<int>> _chunks(List<int> ids) async* {
  for (var i = 0; i < ids.length; i += _chunk) {
    if (i > 0) await Future<void>.delayed(Duration.zero);
    yield ids.sublist(i, i + _chunk > ids.length ? ids.length : i + _chunk);
  }
}

String _marks(List<int> ids) => List.filled(ids.length, '?').join(',');
