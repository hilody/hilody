import 'package:kanaru/src/database/database.dart';

/// SQL builders for one bench library: the formulas that tie a row number `g`
/// to its album, artist, genre and so on, so the tracks and their name rows
/// agree. Everything is bulk SQL.
class LibrarySql {
  LibrarySql({
    required this.artists,
    required this.albums,
    required this.dupMod,
  });

  final int artists;
  final int albums;

  /// Rows `g` and `g + dupMod` share a file name (duplicate hiding).
  final int dupMod;

  // Cubed pseudo-random fraction of an integer: a few artists get most of
  // the albums (thousands of songs), most get a handful.
  static String _cubed(String x, int n) {
    final u = '((($x) * 7919) % 100003 / 100003.0)';
    return 'CAST($u * $u * $u * $n AS INTEGER)';
  }

  /// Row `g`'s album number (about 12 songs per album).
  String get _album => '((g / 12) % $albums)';

  /// The main artist belongs to the album; on compilations (one album in
  /// seven) it changes from song to song.
  String get _artist =>
      'CASE WHEN b % 7 = 3 THEN ${_cubed('g', artists)} '
      'ELSE ${_cubed('b', artists)} END';

  /// The album owner: the main artist, or a spread-out one on compilations.
  String get _owner =>
      'CASE WHEN b % 7 = 3 THEN (b * 13) % $artists '
      'ELSE ${_cubed('b', artists)} END';

  static String key(String x) =>
      "char(97 + (($x) * 31) % 26) || 'rtist ' || ($x)";
  static String name(String x) =>
      "char(65 + (($x) * 31) % 26) || 'rtist ' || ($x)";
  static String albumKey(String b) =>
      "char(97 + ($b * 31) % 26) || 'lbum ' || $b";

  String _rows(int n, int base) =>
      'WITH RECURSIVE n(i, g) AS (SELECT 0, $base UNION ALL '
      'SELECT i + 1, g + 1 FROM n WHERE i < ${n - 1}), '
      'x AS (SELECT i, g, $_album AS b FROM n), '
      'y AS (SELECT *, $_artist AS a, $_owner AS o, '
      '(g * 13 + 7) % $artists AS a2 FROM x) ';

  Future<void> insertTracks(
    AppDatabase db,
    String prefix,
    int sourceId,
    int n,
    int base, {
    required bool local,
    required int addedFrom,
    required int addedSpan,
  }) {
    if (n <= 0) return Future.value();
    final loc = local
        ? "CASE g % 4 WHEN 0 THEN '' WHEN 1 THEN 'g' || (g % 9) || '/' "
              "WHEN 2 THEN 'g' || (g % 9) || '/s' || (g % 31) || '/' "
              "ELSE 'g' || (g % 9) || '/s' || (g % 31) || '/x' || (g % 97) "
              "|| '/' END || 't' || g || '.mp3'"
        : "'$prefix' || i";
    final added = '$addedFrom + i * $addedSpan / $n';
    final status = local
        ? "CASE WHEN g % 100 = 7 THEN 'missing' ELSE 'present' END"
        : "'remote'";
    const noAlbum = 'g % 10 = 1';
    return db.customStatement(
      '${_rows(n, base)}'
      'INSERT INTO tracks (uid, source_id, locator, rel_path, title, '
      'title_sort, title_search, artist, album, album_artist, language, '
      'artist_search, album_search, album_artist_search, genre_search, '
      'album_artist_key, album_title_key, cover_key, track_no, disc_no, year, '
      'duration_ms, bitrate, codec, name_key, status, missing_since, '
      'dup_hidden, added_at, updated_at) '
      "SELECT '$prefix-' || i, $sourceId, $loc, $loc, 'Title ' || g, "
      "CASE WHEN g % 50 = 0 THEN '1' ELSE char(97 + (g * 7919) % 26) END "
      "|| 't' || g, "
      "'t' || g || ' w' || (g % 4000) || CASE WHEN g % 11 < 4 THEN ' love' "
      "ELSE '' END, ${name('a')}, "
      "CASE WHEN $noAlbum THEN NULL ELSE 'Album ' || b END, "
      '${name('o')}, '
      "CASE g % 7 WHEN 0 THEN 'en' WHEN 1 THEN 'vi' WHEN 2 THEN 'ja' "
      "WHEN 3 THEN 'ko' WHEN 4 THEN 'zh' WHEN 5 THEN 'fr' ELSE NULL END, "
      "${key('a')} || CASE WHEN g % 5 < 2 THEN ' ' || ${key('a2')} "
      "ELSE '' END, "
      "CASE WHEN $noAlbum THEN NULL ELSE ${albumKey('b')} END, "
      "${key('o')}, 'genre ' || (g % 50), "
      "CASE WHEN $noAlbum THEN NULL ELSE ${key('o')} END, "
      "CASE WHEN $noAlbum THEN NULL ELSE ${albumKey('b')} END, "
      "CASE WHEN g % 10 <= 1 THEN NULL ELSE 'cv' || b END, "
      '1 + g % 20, 1 + g % 3, '
      'CASE WHEN g % 11 = 0 THEN NULL ELSE 1970 + g % 55 END, '
      '30000 + (g * 7919) % 480000, 128000 + (g % 10) * 32000, '
      "CASE g % 4 WHEN 0 THEN 'flac' WHEN 1 THEN 'mp3' WHEN 2 THEN 'aac' "
      'ELSE NULL END, '
      "${local ? "'k' || (g % $dupMod)" : 'NULL'}, $status, "
      "CASE WHEN ($status) = 'missing' THEN $added ELSE NULL END, "
      '${local ? 'CASE WHEN g % 50 = 3 THEN 1 ELSE 0 END' : '0'}, '
      '$added, $added FROM y',
    );
  }

  /// Artist, album-artist, genre and composer rows of the tracks inserted by
  /// [insertTracks] with the same arguments (found through their uid).
  Future<void> insertNames(
    AppDatabase db,
    String prefix,
    int n,
    int base,
  ) async {
    if (n <= 0) return;
    final join = "JOIN tracks t ON t.uid = '$prefix-' || i";
    Future<void> run(
      String table,
      String cols,
      String select, [
      String? where,
    ]) => db.customStatement(
      '${_rows(n, base)}INSERT OR IGNORE INTO $table (track_id, $cols) '
      '$select FROM y $join ${where == null ? '' : 'WHERE $where'}',
    );
    const artistCols = 'artist_key, artist_name, position';
    await run(
      'track_artists',
      artistCols,
      "SELECT t.id, ${key('a')}, ${name('a')}, 0",
    );
    // A second artist on two songs in five.
    await run(
      'track_artists',
      artistCols,
      "SELECT t.id, ${key('a2')}, ${name('a2')}, 1",
      'g % 5 < 2',
    );
    // Songs without an album have no owner row.
    await run(
      'track_album_artists',
      artistCols,
      "SELECT t.id, ${key('o')}, ${name('o')}, 0",
      'g % 10 <> 1',
    );
    const genreCols = 'genre_key, genre_name, position';
    await run(
      'track_genres',
      genreCols,
      "SELECT t.id, 'genre ' || (g % 50), 'Genre ' || (g % 50), 0",
    );
    await run(
      'track_genres',
      genreCols,
      "SELECT t.id, 'genre ' || ((g * 7) % 50), 'Genre ' || ((g * 7) % 50), 1",
      'g % 3 = 0',
    );
    await run(
      'track_composers',
      'composer_key, composer_name, position',
      "SELECT t.id, 'composer ' || (g % 3000), 'Composer ' || (g % 3000), 0",
      'g % 3 = 0',
    );
  }
}
