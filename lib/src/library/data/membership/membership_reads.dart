import '../../../database/database.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/song_scope.dart';
import '../../domain/membership/library_membership.dart';
import '../browse/scope_sql.dart';
import '../playlists/playlist_sql.dart';

/// Both the confirmation and removal ignore queues, moods and deleted lists.
const writableEntries =
    '''
FROM playlist_entries e
JOIN (SELECT id, uid, name, kind FROM playlists WHERE $writablePlaylistPredicate) p
ON p.id = e.playlist_id
WHERE e.deleted_at IS NULL AND e.track_id IN $jsonEach
''';

Future<Set<TrackId>> inLibraryOfQuery(
  AppDatabase db,
  Iterable<TrackId> ids,
) async {
  final rows = await db
      .customSelect(
        "SELECT id FROM tracks WHERE status = 'remote' AND in_library = 1 AND id IN $jsonEach",
        variables: [jsonList(ids.map((id) => id.value))],
      )
      .get();
  return {for (final row in rows) TrackId(row.read<int>('id'))};
}

Future<MembershipImpact> impactQuery(
  AppDatabase db,
  Iterable<TrackId> ids,
) async {
  final local = <TrackId>{};
  final remote = <TrackId>{};
  final members = <TrackId>{};
  final favorites = <TrackId>{};
  final lists = <TrackId, List<AffectedPlaylist>>{};
  final entryUids = <String>{};
  final savedHeld = <TrackId>{};
  final savedHeldRows = <HeldSavedRow>{};
  final rows = await db
      .customSelect(
        'SELECT id, status, in_library FROM tracks WHERE id IN $jsonEach',
        variables: [jsonList(ids.map((id) => id.value))],
      )
      .get();
  for (final row in rows) {
    final id = TrackId(row.read<int>('id'));
    if (row.read<String>('status') == TrackStatus.remote) {
      remote.add(id);
      if (row.read<int>('in_library') == 1) members.add(id);
    } else {
      local.add(id);
    }
  }
  if (members.isNotEmpty) {
    final memberList = jsonList(members.map((id) => id.value));
    final seenPlaylists = <TrackId, Set<String>>{};
    final entries = await db
        .customSelect(
          'SELECT e.uid AS entry_uid, e.track_id, p.uid, p.name, p.kind '
          '$writableEntries ORDER BY p.name, p.uid, e.uid',
          variables: [memberList],
        )
        .get();
    for (final row in entries) {
      entryUids.add(row.read<String>('entry_uid'));
      final id = TrackId(row.read<int>('track_id'));
      if (row.readNullable<String>('kind') == PlaylistKind.favorites) {
        favorites.add(id);
      } else {
        final playlistUid = row.read<String>('uid');
        if ((seenPlaylists[id] ??= {}).add(playlistUid)) {
          (lists[id] ??= []).add((
            uid: playlistUid,
            name: row.read<String>('name'),
          ));
        }
      }
    }
    final heldRows = await db
        .customSelect(
          'SELECT sit.saved_item_id, sit.track_id '
          'FROM saved_item_tracks sit '
          'JOIN saved_items si ON si.id = sit.saved_item_id '
          'WHERE sit.track_id IN $jsonEach '
          'AND sit.deleted_at IS NULL '
          'AND si.deleted_at IS NULL',
          variables: [memberList],
        )
        .get();
    for (final row in heldRows) {
      final trackId = TrackId(row.read<int>('track_id'));
      savedHeld.add(trackId);
      savedHeldRows.add((
        itemId: row.read<int>('saved_item_id'),
        trackId: trackId,
      ));
    }
  }
  return MembershipImpact(
    localIds: local,
    remoteIds: remote,
    remoteInLibrary: members,
    favoriteRemote: favorites,
    playlistsByTrack: lists,
    writableEntryUids: entryUids,
    savedHeld: savedHeld,
    savedHeldRows: savedHeldRows,
  );
}

Future<SongKinds> kindsQuery(AppDatabase db, SongScope scope) async {
  final where = scopedVisibleWhere(scope);
  final row = await db
      .customSelect(
        "SELECT COUNT(*) AS total, COUNT(*) FILTER (WHERE t.status = 'remote') AS remote "
        'FROM tracks t WHERE ${where.sql}',
        variables: where.vars,
      )
      .getSingle();
  final remote = row.read<int>('remote');
  return (local: row.read<int>('total') - remote, remote: remote);
}

const _excluded =
    "FROM tracks INDEXED BY tracks_excluded WHERE excluded_at IS NOT NULL AND status = 'present'";

Stream<List<ExcludedSong>> excludedSongs(AppDatabase db) => db
    .customSelect(
      'SELECT id, title, artist, album, excluded_at $_excluded ORDER BY excluded_at DESC, id DESC',
      readsFrom: {db.tracks},
    )
    .watch()
    .map(
      (rows) => [
        for (final row in rows)
          (
            id: TrackId(row.read<int>('id')),
            title: row.read<String>('title'),
            artist: row.readNullable<String>('artist'),
            album: row.readNullable<String>('album'),
            excludedAt: row.read<int>('excluded_at'),
          ),
      ],
    );

Stream<int> excludedCount(AppDatabase db) => db
    .customSelect('SELECT COUNT(*) AS n $_excluded', readsFrom: {db.tracks})
    .watchSingle()
    .map((row) => row.read<int>('n'))
    .distinct();
