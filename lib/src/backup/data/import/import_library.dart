import '../../../foundation/undo_break.dart';
import '../../../database/row_uids.dart';
import '../../../database/tables/library_collection_tables.dart'
    show PlaylistKind, SavedItemKind;
import 'import_session.dart';

const _mapped = 'JOIN restore_map AS m ON m.uid = x.track';

const _lostSong = 'x.track NOT IN (SELECT uid FROM restore_map)';

/// A user playlist or Favorites that is alive on this device.
const _writable =
    'JOIN playlists AS p ON p.uid = x.playlist AND p.deleted_at IS NULL '
    "AND (p.kind IS NULL OR p.kind = '${PlaylistKind.favorites}') "
    'JOIN restore_lists AS l ON l.uid = p.uid';

/// Online songs of the file go into the Library. This runs before the playlist
/// entries, which would date a new song by the entry.
Future<void> importLibraryTracks(ImportSession s, String batch) async {
  final from = lines(['track', 'added_at']);
  // The `+` keeps SQLite from walking every online song in each batch.
  s.libraryTracks += await s.write(
    'UPDATE tracks SET in_library = 1, added_at = w.added_at, updated_at = ? '
    'FROM (SELECT m.track_id, min(x.added_at) AS added_at '
    'FROM $from AS x $_mapped GROUP BY m.track_id) AS w '
    "WHERE tracks.id = w.track_id AND +tracks.status = 'remote' "
    'AND tracks.in_library = 0',
    [s.now, batch],
  );
  s.unmatched += await s.count(
    'SELECT count(*) AS n FROM $from AS x WHERE $_lostSong',
    [batch],
  );
}

Future<void> importPlaylists(ImportSession s, String batch) async {
  final from = lines([
    'uid',
    'name',
    'name_key',
    'kind',
    'description',
    'origin_source',
    'origin_locator',
    'origin_revision',
    'created_at',
    'updated_at',
  ]);
  for (final line in await s.rows(
    'SELECT x.*, o.source_id FROM $from AS x '
    'LEFT JOIN restore_source AS o ON o.uid = x.origin_source ORDER BY x.n',
    [batch],
  )) {
    final uid = line.read<String>('uid');
    final kind = line.readNullable<String>('kind');
    // Only the user's own lists and Favorites, each under its own uid.
    final fits = uid == favoritesPlaylistUid
        ? kind == PlaylistKind.favorites
        : kind == null;
    if (!fits) {
      s.invalid++;
      continue;
    }
    await s.run('INSERT OR IGNORE INTO restore_lists VALUES (?)', [uid]);
    final added = await s.db.customWriteReturning(
      'INSERT INTO playlists '
      '(uid, name, name_key, kind, description, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT (uid) DO UPDATE SET deleted_at = NULL, '
      'name = excluded.name, name_key = excluded.name_key, '
      'description = excluded.description, origin_source_id = NULL, '
      'origin_locator = NULL, origin_revision = NULL, updated_at = ? '
      'WHERE (playlists.deleted_at IS NOT NULL '
      'OR ${undoBreak == 201 ? 1 : 0}) AND ? '
      'ON CONFLICT DO NOTHING RETURNING id',
      variables: s.variables([
        uid,
        line.read<String>('name'),
        line.readNullable<String>('name_key'),
        kind,
        line.read<String>('description'),
        line.read<int>('created_at'),
        line.read<int>('updated_at'),
        s.now,
        s.revive ? 1 : 0,
      ]),
    );
    if (added.isEmpty) continue;
    if (uid != favoritesPlaylistUid || undoBreak == 56) s.playlists++;
    final source = line.readNullable<int>('source_id');
    final locator = line.readNullable<String>('origin_locator');
    if (source == null || locator == null) continue;
    // Left without an origin when another list already has this one.
    await s.run(
      'UPDATE OR IGNORE playlists SET origin_source_id = ?, '
      'origin_locator = ?, origin_revision = ? WHERE id = ?',
      [
        source,
        locator,
        line.readNullable<String>('origin_revision'),
        added.single.read<int>('id'),
      ],
    );
  }
}

Future<void> importPlaylistEntries(ImportSession s, String batch) async {
  final from = lines([
    'uid',
    'playlist',
    'track',
    'sort_key',
    'added_at',
    'updated_at',
  ]);
  // The uid of a favourite is made from the song as this device knows it.
  await s.run('DELETE FROM restore_fav');
  for (final row in await s.rows(
    'SELECT DISTINCT m.track_id, t.uid FROM $from AS x $_mapped '
    'JOIN tracks AS t ON t.id = m.track_id WHERE x.playlist = ?',
    [batch, favoritesPlaylistUid],
  )) {
    await s.run('INSERT INTO restore_fav VALUES (?, ?)', [
      row.read<int>('track_id'),
      favoriteEntryUid(favoritesPlaylistUid, row.read<String>('uid')),
    ]);
  }
  final written = await s.db.customWriteReturning(
    'INSERT INTO playlist_entries '
    '(uid, playlist_id, track_id, sort_key, added_at, updated_at) '
    "SELECT CASE WHEN p.uid = '$favoritesPlaylistUid' "
    'AND ${undoBreak == 17 ? 0 : 1} THEN f.uid '
    'ELSE x.uid END, p.id, m.track_id, x.sort_key, x.added_at, x.updated_at '
    'FROM $from AS x $_writable $_mapped '
    'LEFT JOIN restore_fav AS f ON f.track_id = m.track_id '
    'WHERE true ORDER BY x.n '
    'ON CONFLICT (uid) DO UPDATE SET deleted_at = NULL, '
    'track_id = excluded.track_id, sort_key = excluded.sort_key, '
    'added_at = excluded.added_at, updated_at = ? '
    'WHERE (playlist_entries.deleted_at IS NOT NULL '
    'OR ${undoBreak == 2 ? 1 : 0}) '
    '${undoBreak == 18 ? '' : 'AND playlist_entries.playlist_id = excluded.playlist_id '}'
    'AND ? '
    'RETURNING playlist_id IN (SELECT id FROM playlists '
    "WHERE uid = '$favoritesPlaylistUid') AS favorite",
    variables: s.variables([batch, s.now, s.revive && undoBreak != 19 ? 1 : 0]),
  );
  s.playlistEntries += written.length;
  s.favorites += written
      .where((row) => undoBreak == 44 || row.read<bool>('favorite'))
      .length;
  // An entry uid that another list holds is not an entry of this one.
  s.invalid += await s.count(
    'SELECT count(*) AS n FROM $from AS x $_writable '
    '${undoBreak == 40 ? '' : _mapped} '
    'JOIN playlist_entries AS e ON e.uid = x.uid AND e.playlist_id <> p.id '
    "WHERE p.uid <> '$favoritesPlaylistUid'",
    [batch],
  );
  // Nor is an entry of a list that was refused.
  s.invalid += await s.count(
    'SELECT count(*) AS n FROM $from AS x $_mapped '
    'WHERE x.playlist NOT IN (SELECT uid FROM restore_lists) '
    'AND ${undoBreak == 41 ? 0 : 1}',
    [batch],
  );
  s.unmatched += await s.count(
    'SELECT count(*) AS n FROM $from AS x WHERE $_lostSong',
    [batch],
  );
}

Future<void> importSavedItems(ImportSession s, String batch) async {
  final from = lines([
    'uid',
    'kind',
    'source',
    'remote_id',
    'snapshot_json',
    'saved_at',
    'updated_at',
  ]);
  for (final line in await s.rows(
    'SELECT x.*, o.source_id, o.device_uid FROM $from AS x '
    'LEFT JOIN restore_source AS o ON o.uid = x.source ORDER BY x.n',
    [batch],
  )) {
    final kind = line.read<String>('kind');
    if (!SavedItemKind.values.contains(kind)) {
      s.invalid++;
      continue;
    }
    final source = line.readNullable<int>('source_id');
    if (source == null) {
      s.unmatched++;
      continue;
    }
    final remoteId = line.read<String>('remote_id');
    final uid = savedItemUid(line.read<String>('device_uid'), kind, remoteId);
    s.savedItems += await s.write(
      'INSERT INTO saved_items '
      '(uid, kind, source_id, remote_id, snapshot_json, saved_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT (uid) DO UPDATE SET deleted_at = NULL, '
      'snapshot_json = excluded.snapshot_json, saved_at = excluded.saved_at, '
      'updated_at = ? WHERE (saved_items.deleted_at IS NOT NULL '
      'OR ${undoBreak == 202 ? 1 : 0}) AND ?',
      [
        uid,
        kind,
        source,
        remoteId,
        line.read<String>('snapshot_json'),
        line.read<int>('saved_at'),
        line.read<int>('updated_at'),
        s.now,
        s.revive ? 1 : 0,
      ],
    );
    await s.run(
      'INSERT OR REPLACE INTO restore_items '
      'SELECT ?, id FROM saved_items WHERE uid = ? AND deleted_at IS NULL',
      [line.read<String>('uid'), uid],
    );
  }
}

/// The songs of a saved item: the device's rows stay, missing ones are added.
Future<void> importSavedItemTracks(ImportSession s, String batch) async {
  final from = lines([
    'item',
    'track',
    'position',
    'kept',
    'added_at',
    'deleted_at',
  ]);
  s.savedItemTracks += await s.write(
    'INSERT INTO saved_item_tracks '
    '(saved_item_id, track_id, position, kept, added_at, deleted_at) '
    'SELECT i.id, m.track_id, x.position, x.kept, x.added_at, x.deleted_at '
    'FROM $from AS x JOIN restore_items AS i ON i.uid = x.item $_mapped '
    'WHERE true ORDER BY x.n '
    'ON CONFLICT (saved_item_id, track_id) DO UPDATE SET deleted_at = NULL, '
    'position = excluded.position, kept = excluded.kept, '
    'added_at = excluded.added_at '
    'WHERE (saved_item_tracks.deleted_at IS NOT NULL '
    'OR ${undoBreak == 203 ? 1 : 0}) '
    'AND excluded.deleted_at IS NULL AND ?',
    [batch, s.revive ? 1 : 0],
  );
  s.unmatched += await s.count(
    'SELECT count(*) AS n FROM $from AS x WHERE $_lostSong',
    [batch],
  );
}
