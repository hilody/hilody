import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/remote_covers.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/browse/song_scope.dart';
import '../playlists/playlist_reads.dart' show remoteCoverOrigins;
import '../playlists/playlist_sql.dart' show jsonEach, jsonList;
import 'scope_sql.dart';
import 'section_rank_sql.dart';

// Reject missing plugin origins before choosing a winner. SQLite probes the
// source primary key only for remote candidates, keeping one batch of winners.
String _remoteCandidate(String alias) =>
    "$alias.status = 'remote' AND $alias.cover_url IS NOT NULL "
    'AND EXISTS (SELECT 1 FROM sources s WHERE s.id = $alias.source_id '
    "AND s.kind = 'plugin' AND s.root IS NOT NULL)";

/// Albums of visible tracks that have an album tag, ordered by the stored
/// album sort key (then key), so a title sort needs no folding.
///
/// Display artist: `album_display_artist`, else `album_artist`, else the
/// first `track_artists` entry of the group's lowest track id.
///
/// [scope] counts only its tracks (a genre's albums count the genre's
/// tracks). [ownedBy] keeps albums that artist key owns (a visible track of
/// the album has a `track_album_artists` row of it), [notOwnedBy] the
/// others. [featuring] keeps albums that hold a track by that artist key and
/// counts the whole album, not only that artist's share.
/// [newestFirst] orders by year, newest first (no year last), instead of by
/// name.
Future<List<AlbumSummary>> albumSummaries(
  AppDatabase db, {
  SongScope scope = const SongScope.all(),
  String? ownedBy,
  String? notOwnedBy,
  String? featuring,
  bool newestFirst = false,
}) async {
  final q = albumSummariesQuery(
    scope: scope,
    ownedBy: ownedBy,
    notOwnedBy: notOwnedBy,
    featuring: featuring,
    newestFirst: newestFirst,
  );
  final rows = await db
      .customSelect(
        q.sql,
        variables: q.vars,
        readsFrom: {
          db.tracks,
          db.trackArtists,
          if (ownedBy != null || notOwnedBy != null) db.trackAlbumArtists,
          ...scopeTables(db, scope),
        },
      )
      .get();
  return _withCovers(db, rows, _albumFromRow);
}

/// SQLite returns a local key (TEXT) or a representative remote track id
/// (INTEGER). Resolve only the latter, in batches, using the playlist cache
/// identity including the account that owns the track.
Future<List<T>> _withCovers<T>(
  AppDatabase db,
  List<QueryRow> rows,
  T Function(QueryRow, String?, RemoteCoverRef?) build,
) async {
  final origins = await remoteCoverOrigins(db, [
    for (final row in rows)
      if (row.data['cover'] case final int id) id,
  ]);
  return [
    for (final row in rows)
      switch (row.data['cover']) {
        final String key => build(row, key, null),
        final int id when origins[id] != null => build(
          row,
          null,
          remoteCoverOfTrack(origins[id]!),
        ),
        _ => build(row, null, null),
      },
  ];
}

AlbumSummary _albumFromRow(QueryRow r, String? cover, RemoteCoverRef? remote) {
  final key = AlbumKey(
    r.read<String>('artist_key'),
    r.read<String>('title_key'),
  );
  return AlbumSummary(
    key: key.encode(),
    title: r.read<String>('title'),
    artist: key.isVa ? null : r.readNullable<String>('artist'),
    isVa: key.isVa,
    year: r.readNullable<int>('year'),
    trackCount: r.read<int>('tracks'),
    durationMs: r.read<int>('duration'),
    coverKey: cover,
    remoteCover: remote,
    addedAt: r.read<int>('added'),
    maxTrackNo: r.readNullable<int>('max_track_no'),
  );
}

/// The albums of [keys] (encoded `AlbumKey`s), in no particular order, with
/// the numbers of [albumSummaries]. A key that is not a visible album, or does
/// not decode, is left out; the caller orders and handles gaps.
Future<List<AlbumSummary>> albumSummariesFor(
  AppDatabase db,
  List<String> keys,
) async {
  final pairs = _albumPairs(keys);
  if (pairs.isEmpty) return const [];
  final q = albumSummariesQuery(onlyPairs: pairs);
  final rows = await db
      .customSelect(
        q.sql,
        variables: q.vars,
        readsFrom: {db.tracks, db.trackArtists},
      )
      .get();
  return _withCovers(db, rows, _albumFromRow);
}

/// `[artistKey, titleKey]` pairs of the keys that decode.
List<List<String>> _albumPairs(List<String> keys) => [
  for (final k in keys)
    if (AlbumKey.decode(k) case final key?) [key.artistKey, key.titleKey],
];

/// The SQL and variables of [albumSummaries] (same arguments). Public so a
/// plan test runs `EXPLAIN QUERY PLAN` on the production text.
({String sql, List<Variable> vars}) albumSummariesQuery({
  SongScope scope = const SongScope.all(),
  String? ownedBy,
  String? notOwnedBy,
  String? featuring,
  bool newestFirst = false,
  List<List<String>>? onlyPairs,
}) {
  final albumKeyList =
      ownedBy != null ||
      notOwnedBy != null ||
      featuring != null ||
      onlyPairs != null;
  // The whole Albums list reads the visible songs in table order and sorts.
  // Left alone, SQLite walks `tracks_album_key` and jumps to another page for
  // every song whose album is spread over the table (a flat folder, songs added
  // over the years): ten times the page reads at 100k songs.
  final from = scope is AllSongs && !albumKeyList
      ? 'tracks t INDEXED BY tracks_visible'
      : 'tracks t';
  final where = visibleScopeWhere(scope, albumKeyList: albumKeyList)
    ..add('t.album_artist_key IS NOT NULL AND t.album_title_key IS NOT NULL');
  addScope(where, scope);
  if (ownedBy != null) {
    where.add(ownedAlbumsClause(), [Variable.withString(ownedBy)]);
  }
  if (notOwnedBy != null) {
    where.add(ownedAlbumsClause(owned: false), [
      Variable.withString(notOwnedBy),
    ]);
  }
  if (featuring != null) {
    // Not correlated: SQLite builds the album key list once, from the
    // (artist_key, track_id) primary key.
    where.add(
      '(t.album_artist_key, t.album_title_key) IN ('
      'SELECT x.album_artist_key, x.album_title_key FROM track_artists fa '
      'JOIN tracks x ON x.id = fa.track_id WHERE fa.artist_key = ? '
      "AND ${visibleTrackWhere('x')})",
      [Variable.withString(featuring)],
    );
  }
  if (onlyPairs != null) {
    where.add(
      '(t.album_artist_key, t.album_title_key) IN (SELECT '
      "json_extract(value, '\$[0]'), json_extract(value, '\$[1]') "
      'FROM json_each(?))',
      [jsonList(onlyPairs)],
    );
  }
  final name = '${sectionRankSql('MIN(t.album_search)')}, MIN(t.album_search)';
  final order = newestFirst
      ? '(MAX(t.year) IS NULL), MAX(t.year) DESC, $name'
      : name;
  return (
    sql:
        'SELECT t.album_artist_key AS artist_key, '
        't.album_title_key AS title_key, MIN(t.album) AS title, '
        "CASE WHEN t.album_artist_key LIKE char(31)||'va'||char(31)||'%' "
        'THEN NULL ELSE '
        'coalesce(MIN(t.album_display_artist), MIN(t.album_artist), '
        '(SELECT ta.artist_name FROM track_artists ta WHERE ta.position = 0 '
        'AND ta.track_id = (SELECT MIN(t2.id) FROM tracks t2 '
        'WHERE t2.album_artist_key = t.album_artist_key '
        'AND t2.album_title_key = t.album_title_key '
        "AND ${visibleTrackWhere('t2')}))) END AS artist, "
        'MAX(t.year) AS year, COUNT(*) AS tracks, '
        'SUM(coalesce(t.duration_ms, 0)) AS duration, '
        // Hex preserves binary URL order. '/' sorts before every hex digit,
        // so a URL sorts before its extensions. Keep its id in the same MIN.
        "coalesce(MIN(t.cover_key), CAST(substr(MIN(CASE WHEN ${_remoteCandidate('t')} "
        "THEN hex(t.cover_url) || '/' || "
        "printf('%020d', t.id) END), -20) AS INTEGER)) AS cover, "
        'MAX(t.added_at) AS added, '
        'MAX(t.track_no) AS max_track_no '
        'FROM $from WHERE ${where.sql} '
        'GROUP BY t.album_artist_key, t.album_title_key '
        'ORDER BY $order, t.album_artist_key, t.album_title_key',
    vars: where.vars,
  );
}

/// Artists (or, with [role], composers or album owners) of visible tracks,
/// one row per `track_artists` (`track_composers`, `track_album_artists`)
/// key, in no particular order: the caller orders. [scope] counts only its
/// tracks (track count, duration). Album count = own albums (a visible track
/// of the album has an owner row of the key). Photo = cover of the newest own
/// album that has one; the artist page uses the same rule.
Future<List<ArtistSummary>> artistSummaries(
  AppDatabase db, {
  SongScope scope = const SongScope.all(),
  ArtistRole role = ArtistRole.artist,
}) async {
  final q = artistSummariesQuery(scope: scope, role: role);
  final rows = await db
      .customSelect(
        q.sql,
        variables: q.vars,
        readsFrom: {
          db.tracks,
          db.trackAlbumArtists,
          ...scopeTables(db, scope),
          switch (role) {
            ArtistRole.artist => db.trackArtists,
            ArtistRole.composer => db.trackComposers,
            ArtistRole.albumArtist => db.trackAlbumArtists,
          },
        },
      )
      .get();
  return _withCovers(db, rows, _artistFromRow);
}

ArtistSummary _artistFromRow(QueryRow r, String? key, RemoteCoverRef? remote) =>
    ArtistSummary(
      key: ArtistKey(r.read<String>('key')).encode(),
      name: r.read<String>('name'),
      trackCount: r.read<int>('tracks'),
      albumCount: r.read<int>('albums'),
      durationMs: r.read<int>('duration'),
      coverKey: key,
      remoteCover: remote,
    );

/// The artists of [keys] (encoded `ArtistKey`s), in no particular order, with
/// the numbers of [artistSummaries]. A key that is not a visible artist, or
/// does not decode, is left out; the caller orders and handles gaps.
Future<List<ArtistSummary>> artistSummariesFor(
  AppDatabase db,
  List<String> keys,
) async {
  final raw = [
    for (final k in keys)
      if (ArtistKey.decode(k) case final key?) key.key,
  ];
  if (raw.isEmpty) return const [];
  final q = artistSummariesQuery(onlyKeys: raw);
  final rows = await db
      .customSelect(
        q.sql,
        variables: q.vars,
        readsFrom: {db.tracks, db.trackAlbumArtists, db.trackArtists},
      )
      .get();
  return _withCovers(db, rows, _artistFromRow);
}

/// The SQL and variables of [artistSummaries] (same arguments). Public so a
/// plan test runs `EXPLAIN QUERY PLAN` on the production text.
({String sql, List<Variable> vars}) artistSummariesQuery({
  SongScope scope = const SongScope.all(),
  ArtistRole role = ArtistRole.artist,
  List<String>? onlyKeys,
}) {
  // A short key list drives the query: hide the visible-track index, as the
  // album key lists do.
  final where = visibleScopeWhere(scope, albumKeyList: onlyKeys != null);
  addScope(where, scope);
  // Fixed identifiers from the enum (never input).
  final names = switch (role) {
    ArtistRole.artist => TrackNameTable.artists,
    ArtistRole.composer => TrackNameTable.composers,
    ArtistRole.albumArtist => TrackNameTable.albumArtists,
  };
  final keyCol = 'ta.${names.keyColumn}';
  if (onlyKeys != null) {
    where.add('$keyCol IN $jsonEach', [jsonList(onlyKeys)]);
  }
  final nameCol = 'ta.${names.nameColumn}';
  // The whole list of artists or composers starts from the songs. Left alone,
  // SQLite walks the names in key order and looks every song up in between;
  // where the songs of a name lie apart in `tracks`, each is another page that
  // does not fit the 2 MB page cache. At 100k songs the Artists list then
  // makes about 84 000 page reads instead of 29 000, and a phone needed 15 %
  // longer for it. Album artists keep the key order, which saves the sort:
  // measured faster than before whether the songs of an owner lie together or
  // not. A scope or a key list has a better start of its own.
  final songsFirst =
      role != ArtistRole.albumArtist && scope is AllSongs && onlyKeys == null;
  final from = songsFirst
      ? 'tracks t CROSS JOIN ${names.table} ta ON ta.track_id = t.id'
      : '${names.table} ta JOIN tracks t ON t.id = ta.track_id';
  return (
    sql:
        'SELECT $keyCol AS key, MIN($nameCol) AS name, '
        'COUNT(*) AS tracks, SUM(coalesce(t.duration_ms, 0)) AS duration, '
        '(SELECT COUNT(DISTINCT o.album_artist_key || char(0) || '
        'o.album_title_key) FROM track_album_artists oa '
        'CROSS JOIN tracks o ON o.id = oa.track_id '
        'WHERE oa.artist_key = $keyCol '
        "AND o.album_title_key IS NOT NULL AND ${visibleTrackWhere('o')}) "
        'AS albums, '
        '${_artistCoverSql(keyCol)} AS cover '
        'FROM $from WHERE ${where.sql} GROUP BY $keyCol',
    vars: where.vars,
  );
}

/// The photo of the artist whose key is [keyCol]: the cover of the newest own
/// album that has one. The Artists page, the artist page and the Home cards
/// use this one rule.
String _artistCoverSql(String keyCol, {bool localOnly = false}) {
  final cover = localOnly ? 'c.cover_key' : 'coalesce(c.cover_key, c.id)';
  final candidate = localOnly
      ? 'c.cover_key IS NOT NULL'
      : "(c.cover_key IS NOT NULL OR (${_remoteCandidate('c')}))";
  final priority = localOnly ? '' : '(c.cover_key IS NULL), ';
  return '(SELECT $cover FROM track_album_artists ca '
      'CROSS JOIN tracks c ON c.id = ca.track_id '
      'WHERE ca.artist_key = $keyCol '
      'AND c.album_title_key IS NOT NULL AND $candidate '
      "AND ${visibleTrackWhere('c')} "
      'ORDER BY $priority(c.year IS NULL), c.year DESC, c.album_title_key, c.id '
      'LIMIT 1)';
}

/// What an artist card shows, for the artists of [keys] (encoded
/// `ArtistKey`s), in no particular order: key, name, song count and photo,
/// equal to what [artistSummaries] gives. [ArtistSummary.albumCount] and
/// [ArtistSummary.durationMs] are 0: a card does not show them, and reading
/// them costs far more than the rest for an artist who owns thousands of
/// songs (every song of the artist is read again for each). A key that is not
/// a visible artist, or does not decode, is left out. The photo is a cover on this device unless
/// [remoteCovers] also allows one still on the network.
Future<List<ArtistSummary>> artistCardsFor(
  AppDatabase db,
  List<String> keys, {
  bool remoteCovers = false,
}) async {
  final raw = [
    for (final k in keys)
      if (ArtistKey.decode(k) case final key?) key.key,
  ];
  if (raw.isEmpty) return const [];
  final q = artistCardsQuery(raw, localOnly: !remoteCovers);
  final rows = await db
      .customSelect(
        q.sql,
        variables: q.vars,
        readsFrom: {db.tracks, db.trackAlbumArtists, db.trackArtists},
      )
      .get();
  return _withCovers(
    db,
    rows,
    (r, cover, remote) => ArtistSummary(
      key: ArtistKey(r.read<String>('key')).encode(),
      name: r.read<String>('name'),
      trackCount: r.read<int>('tracks'),
      albumCount: 0,
      durationMs: 0,
      coverKey: cover,
      remoteCover: remote,
    ),
  );
}

/// The SQL and variables of [artistCardsFor] for the raw artist [keys]. The
/// artist key list drives the query (`track_artists` primary key), then each
/// song is checked through the small `tracks_visible` index, so the wide
/// track rows are not read for the count.
({String sql, List<Variable> vars}) artistCardsQuery(
  List<String> keys, {
  bool localOnly = true,
}) => (
  sql:
      'SELECT ta.artist_key AS key, MIN(ta.artist_name) AS name, '
      'COUNT(*) AS tracks, ${_artistCoverSql('ta.artist_key', localOnly: localOnly)} AS cover '
      'FROM track_artists ta CROSS JOIN tracks t ON t.id = ta.track_id '
      "WHERE ta.artist_key IN $jsonEach AND ${visibleTrackWhere('t')} "
      'GROUP BY ta.artist_key',
  vars: [jsonList(keys)],
);
