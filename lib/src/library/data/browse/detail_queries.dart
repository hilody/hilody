import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../media/domain/library_keys.dart';
import '../../domain/browse/detail_data.dart';
import '../../domain/browse/menu_targets.dart';
import '../../domain/browse/song_scope.dart';
import 'album_artist_queries.dart';
import 'scope_sql.dart';

/// Albums of [artist]: [ArtistAlbums.own] (the artist is the album artist,
/// newest first) and [ArtistAlbums.appears] (another album artist's albums
/// with a track by the artist, newest first).
Future<ArtistAlbums> artistAlbums(AppDatabase db, ArtistKey artist) async {
  final own = await albumSummaries(db, ownedBy: artist.key, newestFirst: true);
  final appears = await albumSummaries(
    db,
    featuring: artist.key,
    notOwnedBy: artist.key,
    newestFirst: true,
  );
  return ArtistAlbums(own: own, appears: appears);
}

/// Key of the first owner of [album]: the owner row with the lowest position
/// among the album's visible tracks, then the lowest track id. Null when the
/// album has no owner row (no artist at all).
Future<String?> albumOwnerKey(AppDatabase db, AlbumKey album) async {
  final row = await db
      .customSelect(
        'SELECT aa.artist_key FROM track_album_artists aa '
        'JOIN tracks t ON t.id = aa.track_id '
        'WHERE t.album_artist_key = ? AND t.album_title_key = ? '
        "AND ${visibleTrackWhere('t')} "
        'ORDER BY aa.position, t.id LIMIT 1',
        variables: [
          Variable.withString(album.artistKey),
          Variable.withString(album.titleKey),
        ],
        readsFrom: {db.tracks, db.trackAlbumArtists},
      )
      .getSingleOrNull();
  return row?.read<String>('artist_key');
}

/// Name an owner row of a visible track spells for [artist] (stored
/// spelling), or null when the key owns no album.
Future<String?> albumArtistName(AppDatabase db, ArtistKey artist) async {
  final row = await db
      .customSelect(
        'SELECT MIN(aa.artist_name) AS n FROM track_album_artists aa '
        'JOIN tracks t ON t.id = aa.track_id '
        "WHERE aa.artist_key = ? AND ${visibleTrackWhere('t')}",
        variables: [Variable.withString(artist.key)],
        readsFrom: {db.tracks, db.trackAlbumArtists},
      )
      .getSingle();
  return row.readNullable<String>('n');
}

/// Artists and albums inside [scope] (a genre or a language).
Future<GroupShelves> groupShelves(AppDatabase db, SongScope scope) async {
  final artists = await artistSummaries(db, scope: scope);
  artists.sort((a, b) {
    final c = b.trackCount.compareTo(a.trackCount);
    return c != 0 ? c : a.name.compareTo(b.name);
  });
  final albums = await albumSummaries(db, scope: scope, newestFirst: true);
  return GroupShelves(artists: artists, albums: albums);
}

/// The exact statement [groupTotals] runs; public for the plan test.
({String sql, List<Variable> vars}) groupTotalsQuery(SongScope scope) {
  final where = scopedVisibleWhere(scope);
  return (
    sql:
        'SELECT COUNT(*) AS tracks, '
        'SUM(coalesce(t.duration_ms, 0)) AS duration '
        'FROM tracks t WHERE ${where.sql}',
    vars: where.vars,
  );
}

/// Track and duration totals of [scope].
Future<GroupTotals> groupTotals(AppDatabase db, SongScope scope) async {
  final q = groupTotalsQuery(scope);
  final row = await db
      .customSelect(
        q.sql,
        variables: q.vars,
        readsFrom: {db.tracks, ...scopeTables(db, scope)},
      )
      .getSingle();
  return GroupTotals(
    tracks: row.read<int>('tracks'),
    durationMs: row.readNullable<int>('duration') ?? 0,
  );
}
