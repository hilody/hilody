import 'package:drift/drift.dart';
import 'package:hilody_source_api/hilody_source_api.dart'
    show CloudSourceTraits;

import '../../../database/database.dart';
import '../../../database/remote_library_folders.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/menu_targets.dart';
import '../../domain/browse/song_scope.dart';
import '../../domain/cloud/song_folder.dart';
import '../track_path_sql.dart';
import 'scope_sql.dart';

const _chunk = 500;

String _lastSegment(String key) => key.substring(key.lastIndexOf('/') + 1);

bool _songsDirectly(
  CloudSourceTraits? Function(String kind)? traitsOf,
  String kind,
) =>
    kind != SourceKind.local &&
    kind != SourceKind.plugin &&
    (traitsOf?.call(kind)?.songsDirectlyInFolder ?? false);

/// Where "Đi tới" of [id] leads. Null when the track is gone or hidden; a
/// remote (plugin) row is found too, with no artists or file path (its folder
/// is not a library folder; the menu leaves the folder links out).
Future<TrackLinks?> trackLinks(
  AppDatabase db,
  TrackId id, {
  CloudSourceTraits? Function(String kind)? traitsOf,
}) async {
  final row = await db
      .customSelect(
        'SELECT t.source_id, t.lib, s.uid AS source_uid, s.name AS source_name, '
        's.kind AS source_kind, s.deleted_at IS NOT NULL AS source_removed, '
        't.album, t.album_artist, t.album_display_artist, t.album_artist_key, t.album_title_key, '
        '(SELECT aa.artist_key FROM track_album_artists aa '
        'WHERE aa.track_id = t.id ORDER BY aa.position LIMIT 1) AS owner_key, '
        't.rel_path, m.root AS mount_root, '
        '$trackDirSql AS dir FROM tracks t JOIN sources s ON s.id = t.source_id '
        'LEFT JOIN source_mounts m ON m.source_id = t.source_id '
        'WHERE t.id = ? AND ${playableTrackWhere('t')} AND t.dup_hidden = 0',
        variables: [Variable.withInt(id.value)],
        readsFrom: {
          db.tracks,
          db.sources,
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
  final isVa = aKey != null && isVaArtistKey(aKey);
  final ownerKey = row.readNullable<String>('owner_key');
  final albumArtists = [
    if (!isVa &&
        albumArtist != null &&
        albumArtist.isNotEmpty &&
        ownerKey != null &&
        !artists.any((a) => a.key.key == ownerKey))
      ArtistRef(
        ArtistKey(ownerKey),
        row.readNullable<String>('album_display_artist') ?? albumArtist,
      ),
  ];
  final titleKey = row.readNullable<String>('album_title_key');
  final sourceId = row.read<int>('source_id');
  final path = row.read<String>('rel_path');
  final directly = _songsDirectly(traitsOf, row.read<String>('source_kind'));
  final dir = directly
      ? songFolderOf(path, directly: true).folder
      : row.read<String>('dir');
  final folderName = directly && dir.isNotEmpty
      ? await libraryFolderName(db, sourceId, dir)
      : dir.isEmpty
      ? row.read<String>('source_name')
      : _lastSegment(dir);
  final siblings = path.isEmpty
      ? 0
      : await _directCount(db, sourceId, dir, directly: directly);
  return TrackLinks(
    inLibrary: row.read<int>('lib') == 1,
    albumKey: titleKey == null || aKey == null
        ? null
        : AlbumKey(aKey, titleKey),
    albumTitle: row.readNullable<String>('album'),
    artists: artists,
    albumArtists: albumArtists,
    // A folder that never had a name cannot be linked without showing its id.
    folder: path.isEmpty || folderName == null
        ? null
        : FolderRef(
            sourceId: sourceId,
            sourceUid: row.read<String>('source_uid'),
            folderKey: dir,
            name: folderName,
            wholeName: directly && dir.isNotEmpty,
            songCount: siblings,
          ),
    filePath: path.isEmpty
        ? null
        : trackFilePath(row.readNullable<String>('mount_root'), path),
    sourceName: row.read<String>('source_name'),
    sourceRemoved: row.read<bool>('source_removed'),
  );
}

Future<int> _directCount(
  AppDatabase db,
  int sourceId,
  String dir, {
  required bool directly,
}) async {
  final where = SqlWhere()..add(localFileWhere('t'));
  addScope(
    where,
    SongScope.folder(sourceId, dir, direct: !(directly && dir.isNotEmpty)),
  );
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
  // Only path-based files have a folder. The status term keeps `tracks_status` for
  // the whole library; every narrower scope (an album, a language, a
  // child-table key) hides it with `+` so its own key drives the query. The
  // folder scope already carries the term.
  final where = scopedVisibleWhere(scope);
  if (scope is! FolderSongs) {
    where.add("t.rel_path <> ''");
    where.add(presentFileWhere('t', useIndex: scope is AllSongs));
  }
  return (
    sql:
        'SELECT t.source_id, s.uid AS source_uid, s.name AS source_name, '
        's.kind AS source_kind, $trackDirSql AS dir, COUNT(*) AS n '
        'FROM tracks t JOIN sources s ON s.id = t.source_id '
        'WHERE ${where.sql} GROUP BY t.source_id, dir',
    vars: where.vars,
  );
}

/// The folders that hold the tracks of [scope], each with how many of them
/// sit directly in it; most files first.
Future<List<FolderRef>> foldersOf(
  AppDatabase db,
  SongScope scope, {
  CloudSourceTraits? Function(String kind)? traitsOf,
}) async {
  final q = foldersOfQuery(scope);
  final rows = await db
      .customSelect(
        q.sql,
        variables: q.vars,
        readsFrom: {db.tracks, ...scopeTables(db, scope), db.sources},
      )
      .get();
  // The directories of a source with `songsDirectlyInFolder` are its ids, so
  // their counts add up under the first part.
  final folders =
      <(int, String), ({String uid, String name, bool directly, int songs})>{};
  for (final r in rows) {
    final directly = _songsDirectly(traitsOf, r.read<String>('source_kind'));
    final dir = r.read<String>('dir');
    final key = (r.read<int>('source_id'), directly ? firstPartOf(dir) : dir);
    folders[key] = (
      uid: r.read<String>('source_uid'),
      name: r.read<String>('source_name'),
      directly: directly,
      songs: (folders[key]?.songs ?? 0) + r.read<int>('n'),
    );
  }
  final out = <FolderRef>[];
  for (final MapEntry(key: (sourceId, dir), value: folder) in folders.entries) {
    final name = dir.isEmpty
        ? folder.name
        : folder.directly
        ? await libraryFolderName(db, sourceId, dir)
        : _lastSegment(dir);
    if (name == null) continue;
    out.add(
      FolderRef(
        sourceId: sourceId,
        sourceUid: folder.uid,
        folderKey: dir,
        name: name,
        wholeName: folder.directly && dir.isNotEmpty,
        songCount: folder.songs,
      ),
    );
  }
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
