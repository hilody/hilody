// SQL of the Home reads, nothing else. Two predicates decide which tracks a
// shelf may show:
//
// * library: a visible song (`visibleTrackWhere`, `lib = 1`: a local file or an
//   online song the user put in the Library). Mới thêm, the newest-added
//   probe and `hasTracks`. Album / Nghệ sĩ gần đây count local songs only
//   (online songs have no album page there): the album keys add
//   `status = 'present'`, the artist keys add `notOnlineLibraryWhere` (it
//   keeps the covering `tracks_visible` read).
// * played: the library predicate or a `remote` row. Nghe gần đây and Kí ức.
//   Kí ức also keeps a local song the user excluded (Loại): a memory of
//   what was played, not a library view (duplicate-hidden copies still go).
//
// No query knows the state of a plugin: a locked or removed plugin's song
// stays on the played shelves and the card shows it. Numbered parameters
// only (never a bare `?` beside `?1`), and no OFFSET anywhere.
//
// Plans (a test runs EXPLAIN on each statement, with and without stats):
// recent walks `play_stats_last`; added / newest walk `tracks_added_at`
// (named with INDEXED BY: without `sqlite_stat1` the planner picks
// `tracks_visible` and sorts every visible row); memories walk
// `play_log_played_at`.

import '../../../database/track_visibility.dart';

/// Library songs (`lib = 1`) of table alias [alias].
String libraryWhere(String alias) => visibleTrackWhere(alias);

/// Library songs and every `remote` row of table alias [alias]. Wrapped in
/// brackets because it is used after `AND`.
String playedWhere(String alias) =>
    "(${visibleTrackWhere(alias)} OR $alias.status = 'remote')";

final _library = libraryWhere('t');
final _localLibrary = localFileWhere('t');
final _localLibraryCovered = '$_library AND ${notOnlineLibraryWhere('t')}';
final _played = playedWhere('t');
final _remembered = "($_played OR (t.status = 'present' AND t.dup_hidden = 0))";

/// Newest played songs, `?1` = limit. `CROSS JOIN` keeps `play_stats` the
/// outer loop (its partial index orders it), the track is a rowid probe.
final homeRecentSql =
    'SELECT s.track_id AS id FROM play_stats s '
    'CROSS JOIN tracks t ON t.id = s.track_id '
    'WHERE s.last_played_at IS NOT NULL AND $_played '
    'ORDER BY s.last_played_at DESC, s.track_id DESC LIMIT ?1';

/// Songs played in `[?1, ?2)`, most plays first, at most `?3`: played songs
/// plus excluded local files. The predicate is inside the limited read, so a
/// gone song never shortens it.
final homeMemoriesSql =
    'SELECT p.track_id AS id, count(*) AS n, max(p.played_at) AS last '
    'FROM play_log p INDEXED BY play_log_played_at '
    'CROSS JOIN tracks t ON t.id = p.track_id '
    'WHERE p.deleted_at IS NULL AND p.skipped = 0 '
    'AND p.played_at >= ?1 AND p.played_at < ?2 AND $_remembered '
    'GROUP BY p.track_id ORDER BY n DESC, last DESC, p.track_id LIMIT ?3';

/// Library songs added in `[?1, ?2)` (a null bound is open), newest first,
/// at most `?3`.
final homeAddedSql =
    'SELECT t.id AS id FROM tracks t INDEXED BY tracks_added_at '
    'WHERE t.added_at >= coalesce(?1, -9223372036854775808) '
    'AND t.added_at < coalesce(?2, 9223372036854775807) AND $_library '
    'ORDER BY t.added_at DESC, t.id DESC LIMIT ?3';

/// `added_at` of the newest library song.
final homeNewestAddedSql =
    'SELECT t.added_at AS at FROM tracks t INDEXED BY tracks_added_at '
    'WHERE $_library ORDER BY t.added_at DESC, t.id DESC LIMIT 1';

/// `added_at` of the oldest library song.
final homeOldestAddedSql =
    'SELECT t.added_at AS at FROM tracks t INDEXED BY tracks_added_at '
    'WHERE $_library ORDER BY t.added_at ASC, t.id ASC LIMIT 1';

/// Whether the library holds a song.
final homeHasTracksSql =
    'SELECT EXISTS(SELECT 1 FROM tracks t WHERE $_library) AS has_tracks';

/// One probe per day: `?1` is a JSON array of `[start, end]` epoch-ms pairs;
/// each row says whether a library song was added in `[start, end)`. A first
/// scan adds the whole library on one day, so the days are probed, never
/// read from all rows.
final homeAddedDaysSql =
    'SELECT json_extract(d.value, \'\$[0]\') AS day_start, EXISTS('
    'SELECT 1 FROM tracks t INDEXED BY tracks_added_at '
    'WHERE t.added_at >= json_extract(d.value, \'\$[0]\') '
    'AND t.added_at < json_extract(d.value, \'\$[1]\') AND $_library'
    ') AS has_added FROM json_each(?1) d';

/// The newest `?1` played songs (`homeRecencyCap`): the one window the album
/// and artist reads look into.
const _recentWindow =
    'SELECT track_id, last_played_at AS last FROM play_stats '
    'WHERE last_played_at IS NOT NULL '
    'ORDER BY last_played_at DESC, track_id DESC LIMIT ?1';

/// Library albums by the newest play of one of their library songs among the
/// window, `?1` = window size, `?2` = limit.
final homeAlbumKeysSql =
    'WITH w AS ($_recentWindow) '
    'SELECT t.album_artist_key AS artist_key, t.album_title_key AS title_key, '
    'max(w.last) AS last FROM w CROSS JOIN tracks t ON t.id = w.track_id '
    'WHERE $_localLibrary '
    'AND t.album_artist_key IS NOT NULL AND t.album_title_key IS NOT NULL '
    'GROUP BY t.album_artist_key, t.album_title_key '
    'ORDER BY last DESC, t.album_artist_key, t.album_title_key LIMIT ?2';

/// Library artists (`track_artists` keys) by the newest play of one of their
/// local library songs among the window, `?1` = window size, `?2` = limit.
/// Online songs are left out through the covering indexes, not `status`.
final homeArtistKeysSql =
    'WITH w AS ($_recentWindow) '
    'SELECT ta.artist_key AS key, max(w.last) AS last '
    'FROM w CROSS JOIN tracks t ON t.id = w.track_id '
    'CROSS JOIN track_artists ta ON ta.track_id = t.id '
    'WHERE $_localLibraryCovered GROUP BY ta.artist_key '
    'ORDER BY last DESC, ta.artist_key LIMIT ?2';

/// Every statement, by name, for the plan test.
final homeStatements = <String, ({String sql, int vars})>{
  'recent': (sql: homeRecentSql, vars: 1),
  'memories': (sql: homeMemoriesSql, vars: 3),
  'added': (sql: homeAddedSql, vars: 3),
  'newest': (sql: homeNewestAddedSql, vars: 0),
  'oldest': (sql: homeOldestAddedSql, vars: 0),
  'hasTracks': (sql: homeHasTracksSql, vars: 0),
  'albums': (sql: homeAlbumKeysSql, vars: 2),
  'artists': (sql: homeArtistKeysSql, vars: 2),
};
