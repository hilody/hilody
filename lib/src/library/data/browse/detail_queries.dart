import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../database/playlist_entry_sql.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/browse/detail_data.dart';
import '../../domain/browse/menu_targets.dart';
import '../../domain/browse/release_kind.dart';
import '../../domain/browse/song_scope.dart';
import 'album_artist_queries.dart';
import 'scope_sql.dart';

/// Albums of [artist], newest first, split into three shelves by [kindOf]:
/// [ArtistAlbums.own] (own albums), [ArtistAlbums.singles] (own `single`/`ep`),
/// and [ArtistAlbums.appears] (other album artists' albums and Various Artists).
Future<ArtistAlbums> artistAlbums(AppDatabase db, ArtistKey artist) async {
  final ownRaw = await albumSummaries(
    db,
    ownedBy: artist.key,
    newestFirst: true,
  );
  final appearsRaw = await albumSummaries(
    db,
    featuring: artist.key,
    notOwnedBy: artist.key,
    newestFirst: true,
  );
  if (ownRaw.isEmpty) {
    return ArtistAlbums(own: const [], singles: const [], appears: appearsRaw);
  }
  final releaseTypes = await _ownedReleaseTypes(db, artist.key);
  final own = <AlbumSummary>[];
  final singles = <AlbumSummary>[];
  final extraAppears = <AlbumSummary>[];
  for (final a in ownRaw) {
    final rt = releaseTypes[a.key];
    final withType = rt == null
        ? a
        : AlbumSummary(
            key: a.key,
            title: a.title,
            artist: a.artist,
            isVa: a.isVa,
            year: a.year,
            trackCount: a.trackCount,
            durationMs: a.durationMs,
            coverKey: a.coverKey,
            remoteCover: a.remoteCover,
            addedAt: a.addedAt,
            maxTrackNo: a.maxTrackNo,
            releaseType: rt,
          );
    switch (kindOf(rt, isVa: a.isVa, isOwner: true)) {
      case ReleaseKind.album:
        own.add(withType);
      case ReleaseKind.singleEp:
        singles.add(withType);
      case ReleaseKind.appearsOn:
        extraAppears.add(withType);
    }
  }
  final appears = extraAppears.isEmpty
      ? appearsRaw
      : [...extraAppears, ...appearsRaw];
  return ArtistAlbums(own: own, singles: singles, appears: appears);
}

/// `MAX(release_type)` per album owned by [artistKey], keyed by encoded
/// [AlbumKey]. Kept out of `albumSummariesQuery` so the main Albums tab does
/// not touch `release_type`.
Future<Map<String, String>> _ownedReleaseTypes(
  AppDatabase db,
  String artistKey,
) async {
  final where = visibleScopeWhere(const SongScope.all(), albumKeyList: true)
    ..add('t.album_artist_key IS NOT NULL AND t.album_title_key IS NOT NULL')
    ..add(ownedAlbumsClause(), [Variable.withString(artistKey)]);
  final rows = await db
      .customSelect(
        'SELECT t.album_artist_key AS artist_key, '
        't.album_title_key AS title_key, '
        'MAX(t.release_type) AS release_type '
        'FROM tracks t WHERE ${where.sql} '
        'GROUP BY t.album_artist_key, t.album_title_key',
        variables: where.vars,
        readsFrom: {db.tracks, db.trackAlbumArtists},
      )
      .get();
  final out = <String, String>{};
  for (final r in rows) {
    final rt = r.readNullable<String>('release_type');
    if (rt == null || rt.isEmpty) continue;
    final key = AlbumKey(
      r.read<String>('artist_key'),
      r.read<String>('title_key'),
    ).encode();
    out[key] = rt;
  }
  return out;
}

/// Distinct owners of [album] in tag position order (lowest `position`, then
/// lowest `track_id`). Empty for Various Artists albums or albums without any
/// owner row.
Future<List<ArtistRef>> albumOwners(AppDatabase db, AlbumKey album) async {
  if (album.isVa) return const [];
  final rows = await db
      .customSelect(
        'SELECT aa.artist_key, MIN(aa.artist_name) AS artist_name '
        'FROM track_album_artists aa '
        'JOIN tracks t ON t.id = aa.track_id '
        'WHERE t.album_artist_key = ? AND t.album_title_key = ? '
        "AND ${visibleTrackWhere('t')} "
        'GROUP BY aa.artist_key '
        'ORDER BY MIN(aa.position), MIN(t.id)',
        variables: [
          Variable.withString(album.artistKey),
          Variable.withString(album.titleKey),
        ],
        readsFrom: {db.tracks, db.trackAlbumArtists},
      )
      .get();
  return [
    for (final r in rows)
      ArtistRef(
        ArtistKey(r.read<String>('artist_key')),
        r.read<String>('artist_name'),
      ),
  ];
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

/// Ids of the visible tracks of the album [key].
Future<List<TrackId>> albumSongIds(AppDatabase db, AlbumKey key) async {
  final where = scopedVisibleWhere(SongScope.album(key));
  final rows = await db
      .customSelect(
        'SELECT t.id FROM tracks t WHERE ${where.sql}',
        variables: where.vars,
        readsFrom: {db.tracks},
      )
      .get();
  return [for (final r in rows) TrackId(r.read<int>('id'))];
}

/// The album that lists most of [ids] now; null when none of them is listed.
Future<AlbumKey?> albumHolding(AppDatabase db, List<TrackId> ids) async {
  final where = visibleScopeWhere(const SongScope.all(), albumKeyList: true)
    ..add('t.id IN $jsonEach', [jsonList(ids.map((id) => id.value))])
    ..add('t.album_artist_key IS NOT NULL AND t.album_title_key IS NOT NULL');
  final row = await db
      .customSelect(
        'SELECT t.album_artist_key AS a, t.album_title_key AS b '
        'FROM tracks t WHERE ${where.sql} '
        'GROUP BY a, b ORDER BY COUNT(*) DESC, a, b LIMIT 1',
        variables: where.vars,
        readsFrom: {db.tracks},
      )
      .getSingleOrNull();
  return row == null
      ? null
      : AlbumKey(row.read<String>('a'), row.read<String>('b'));
}
