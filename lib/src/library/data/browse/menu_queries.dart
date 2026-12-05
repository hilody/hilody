import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/menu_targets.dart';
import '../../domain/browse/song_scope.dart';
import '../track_path_sql.dart';
import 'scope_sql.dart';

const _chunk = 500;

String _lastSegment(String key) => key.substring(key.lastIndexOf('/') + 1);

/// Where "Đi tới" of [id] leads. Null when the track is gone or hidden; a
/// remote (plugin) row is found too, with no artists or file path (its folder
/// is not a library folder; the menu leaves the folder links out).
Future<TrackLinks?> trackLinks(AppDatabase db, TrackId id) async {
  final row = await db
      .customSelect(
        'SELECT t.source_id, s.uid AS source_uid, s.name AS source_name, '
        // A plugin source is live while its install is not removed and the
        // source belongs to that install (same rule as
        // `pluginSourceAccount`: a file or link reinstall is a new account).
        "(s.kind = 'plugin' AND NOT EXISTS (SELECT 1 FROM plugins p "
        'WHERE p.install_id = s.root AND p.removed_at IS NULL '
        "AND s.account IS (CASE WHEN p.origin = 'repo' THEN NULL "
        "ELSE 'install:' || p.installed_at END))) AS plugin_gone, "
        't.album, t.album_artist, t.album_display_artist, t.album_artist_key, t.album_title_key, '
        '(SELECT aa.artist_key FROM track_album_artists aa '
        'WHERE aa.track_id = t.id ORDER BY aa.position LIMIT 1) AS owner_key, '
        't.locator, m.root AS mount_root, '
        '$trackDirSql AS dir FROM tracks t JOIN sources s ON s.id = t.source_id '
        'LEFT JOIN source_mounts m ON m.source_id = t.source_id '
        'WHERE t.id = ? AND ${playableTrackWhere('t')} AND t.dup_hidden = 0',
        variables: [Variable.withInt(id.value)],
        readsFrom: {
          db.tracks,
          db.sources,
          db.plugins,
          db.sourceMounts,
          db.trackAlbumArtists,
        },
      )
      .getSingleOrNull();
  if (row == null) return null;
  final artistRows = await db
      .customSelect(
        'SELECT artist_key, artist_name FROM track_artists '
        'WHERE track_id = ? ORDER BY position',
        variables: [Variable.withInt(id.value)],
        readsFrom: {db.trackArtists},
      )
      .get();
  final artists = [
    for (final r in artistRows)
      ArtistRef(
        ArtistKey(r.read<String>('artist_key')),
        r.read<String>('artist_name'),
      ),
  ];
  // The link goes to the first owner of the album; the name shown is the
  // display artist when the album has one.
  final albumArtist = row.readNullable<String>('album_artist')?.trim();
  final aKey = row.readNullable<String>('album_artist_key');
  final ownerKey = row.readNullable<String>('owner_key');
  final albumArtists = [
    if (albumArtist != null &&
        albumArtist.isNotEmpty &&
        ownerKey != null &&
        !artists.any((a) => a.key.key == ownerKey))
      ArtistRef(
        ArtistKey(ownerKey),
        row.readNullable<String>('album_display_artist') ?? albumArtist,
      ),
  ];
  final titleKey = row.readNullable<String>('album_title_key');
  final dir = row.read<String>('dir');
  final sourceId = row.read<int>('source_id');
  final siblings = await _directCount(db, sourceId, dir);
  return TrackLinks(
    albumKey: titleKey == null || aKey == null
        ? null
        : AlbumKey(aKey, titleKey),
    albumTitle: row.readNullable<String>('album'),
    artists: artists,
    albumArtists: albumArtists,
    folder: FolderRef(
      sourceId: sourceId,
      sourceUid: row.read<String>('source_uid'),
      folderKey: dir,
      name: dir.isEmpty ? row.read<String>('source_name') : _lastSegment(dir),
      songCount: siblings,
    ),
    filePath: trackFilePath(
      row.readNullable<String>('mount_root'),
      row.read<String>('locator'),
    ),
    sourceName: row.read<String>('source_name'),
    pluginGone: row.read<bool>('plugin_gone'),
  );
}

Future<int> _directCount(AppDatabase db, int sourceId, String dir) async {
  final where = SqlWhere()..add(visibleTrackWhere('t'));
  addScope(where, SongScope.folder(sourceId, dir, direct: true));
  final row = await db
      .customSelect(
        'SELECT COUNT(*) AS n FROM tracks t WHERE ${where.sql}',
        variables: where.vars,
        readsFrom: {db.tracks},
      )
      .getSingle();
  return row.read<int>('n');
}

/// The exact statement [foldersOf] runs; public for the plan test.
({String sql, List<Variable> vars}) foldersOfQuery(SongScope scope) {
  final where = scopedVisibleWhere(scope);
  return (
    sql:
        'SELECT t.source_id, s.uid AS source_uid, s.name AS source_name, '
        '$trackDirSql AS dir, COUNT(*) AS n '
        'FROM tracks t JOIN sources s ON s.id = t.source_id '
        'WHERE ${where.sql} GROUP BY t.source_id, dir',
    vars: where.vars,
  );
}

/// The folders that hold the tracks of [scope], each with how many of them
/// sit directly in it; most files first.
Future<List<FolderRef>> foldersOf(AppDatabase db, SongScope scope) async {
  final q = foldersOfQuery(scope);
  final rows = await db
      .customSelect(
        q.sql,
        variables: q.vars,
        readsFrom: {db.tracks, ...scopeTables(db, scope), db.sources},
      )
      .get();
  final out = [
    for (final r in rows)
      FolderRef(
        sourceId: r.read<int>('source_id'),
        sourceUid: r.read<String>('source_uid'),
        folderKey: r.read<String>('dir'),
        name: r.read<String>('dir').isEmpty
            ? r.read<String>('source_name')
            : _lastSegment(r.read<String>('dir')),
        songCount: r.read<int>('n'),
      ),
  ];
  out.sort((a, b) {
    final c = b.songCount.compareTo(a.songCount);
    return c != 0 ? c : a.folderKey.compareTo(b.folderKey);
  });
  return out;
}

/// Total duration of the playable tracks (present or remote) among [ids], and
/// the ids that are not (gone, hidden, missing). Reads in chunks, never rows.
Future<({int durationMs, List<TrackId> absent})> selectionDuration(
  AppDatabase db,
  List<TrackId> ids,
) async {
  var total = 0;
  final absent = <TrackId>[];
  for (var i = 0; i < ids.length; i += _chunk) {
    final chunk = ids.sublist(
      i,
      i + _chunk > ids.length ? ids.length : i + _chunk,
    );
    final rows = await db
        .customSelect(
          'SELECT t.id, t.duration_ms FROM tracks t '
          'WHERE ${playableTrackWhere('t')} AND t.dup_hidden = 0 '
          'AND t.id IN (${List.filled(chunk.length, '?').join(',')})',
          variables: [for (final id in chunk) Variable.withInt(id.value)],
          readsFrom: {db.tracks},
        )
        .get();
    final present = <int>{};
    for (final r in rows) {
      present.add(r.read<int>('id'));
      total += r.readNullable<int>('duration_ms') ?? 0;
    }
    for (final id in chunk) {
      if (!present.contains(id.value)) absent.add(id);
    }
  }
  return (durationMs: total, absent: absent);
}
