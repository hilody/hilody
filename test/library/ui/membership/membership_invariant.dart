import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/playlists/playlist_sql.dart';

/// Asserts that no online (`remote`) song outside the library (`in_library = 0`)
/// has a live entry in any writable playlist (normal, imported, or Favorites).
Future<void> expectLibraryMembershipInvariant(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT t.id AS track_id, p.uid AS playlist_uid '
        'FROM tracks t '
        'JOIN playlist_entries e ON e.track_id = t.id AND e.deleted_at IS NULL '
        'JOIN (SELECT id, uid FROM playlists WHERE $writablePlaylistPredicate) p '
        'ON p.id = e.playlist_id '
        "WHERE t.status = 'remote' AND t.in_library = 0",
      )
      .get();
  expect(
    rows,
    isEmpty,
    reason:
        'remote track outside library still in writable playlist: '
        '${rows.map((r) => (r.read<int>('track_id'), r.read<String>('playlist_uid'))).toList()}',
  );
}

/// Asserts that no online (`remote`) song outside the library (`in_library = 0`)
/// has a non-tombstoned row in a live saved item.
Future<void> expectSavedItemInvariant(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT t.id AS track_id, si.uid AS item_uid '
        'FROM tracks t '
        'JOIN saved_item_tracks sit ON sit.track_id = t.id '
        'AND sit.deleted_at IS NULL '
        'JOIN saved_items si ON si.id = sit.saved_item_id '
        'AND si.deleted_at IS NULL '
        "WHERE t.status = 'remote' AND t.in_library = 0",
      )
      .get();
  expect(
    rows,
    isEmpty,
    reason:
        'remote track outside library still held by live saved item: '
        '${rows.map((r) => (r.read<int>('track_id'), r.read<String>('item_uid'))).toList()}',
  );
}
