import 'package:kanaru/src/database/database.dart';

import '../../database/support/test_db.dart';
import '../home/data/home_fixture.dart';

/// "Now" of the bench library: Home windows and added dates are relative to
/// it, so two runs on different days see the same data.
final DateTime benchNow = DateTime(2026, 12, 9, 12);

/// How many rows of each kind a bench database holds.
class LibraryShape {
  const LibraryShape({
    required this.name,
    required this.local,
    required this.remote,
    this.remoteInLibrary = 0,
    this.excluded = 0,
  });

  final String name;

  /// Rows of the local source (`present`, about 1 % `missing`, 2 % hidden as
  /// duplicates).
  final int local;

  /// Rows on the two plugin sources (`remote`).
  final int remote;

  /// Of [remote], how many the user put in the Library (needs the
  /// `in_library` column, so only schemas that have it).
  final int remoteInLibrary;

  /// Local rows the user took out of the Library (needs `excluded_at`).
  final int excluded;

  bool get needsLibraryColumns => remoteInLibrary > 0 || excluded > 0;

  static const s0 = LibraryShape(name: 'S0', local: 100000, remote: 25000);
  static const s0Big = LibraryShape(
    name: 'S0-105k',
    local: 105000,
    remote: 20000,
  );
  static const s1 = LibraryShape(
    name: 'S1',
    local: 100000,
    remote: 25000,
    remoteInLibrary: 5000,
    excluded: 200,
  );

  static const all = [s0, s0Big, s1];

  static LibraryShape? named(String name) {
    for (final s in all) {
      if (s.name == name) return s;
    }
    return null;
  }

  /// The same shape with every count multiplied by [factor] (smoke runs).
  LibraryShape scaled(double factor) => factor == 1
      ? this
      : LibraryShape(
          name: name,
          local: _atLeast(local * factor, 50),
          remote: _atLeast(remote * factor, 20),
          remoteInLibrary: remoteInLibrary == 0
              ? 0
              : _atLeast(remoteInLibrary * factor, 5),
          excluded: excluded == 0 ? 0 : _atLeast(excluded * factor, 2),
        );
}

int _atLeast(double v, int min) => v.round() < min ? min : v.round();

/// What [seedLibraryScale] made.
class SeededLibrary {
  const SeededLibrary({
    required this.localSourceId,
    required this.pluginSourceIds,
    required this.artists,
    required this.albums,
    required this.hasLibraryColumns,
  });

  final int localSourceId;
  final List<int> pluginSourceIds;
  final int artists;
  final int albums;

  /// The `tracks` table has `in_library` and `excluded_at`.
  final bool hasLibraryColumns;
}

/// Whether `tracks` has every column of [names] (the user columns of the
/// Library are not in older schemas).
Future<bool> tracksHaveColumns(AppDatabase db, List<String> names) async {
  final rows = await db.customSelect('PRAGMA table_info(tracks)').get();
  final have = {for (final r in rows) r.data['name'] as String};
  return names.every(have.contains);
}

/// Fills [db] with a deterministic library of [shape], with bulk SQL only.
///
/// Local rows have keys, name rows, folder-shaped locators, covers and FTS
/// text (through the normal triggers); artists are uneven (a few own
/// thousands of songs). Remote rows share the artist and album key pools, so
/// an artist page reads both. `play_log` has plays of local and remote songs,
/// some of them this month and some a year ago, so every Home shelf has rows.
/// Remote rows are out of the Library unless [shape] says otherwise. Columns
/// that only newer schemas have are written only when they exist.
Future<SeededLibrary> seedLibraryScale(
  AppDatabase db, {
  required LibraryShape shape,
}) async {
  final hasColumns = await tracksHaveColumns(db, ['in_library', 'excluded_at']);
  if (shape.needsLibraryColumns && !hasColumns) {
    throw StateError('shape ${shape.name} needs in_library and excluded_at');
  }
  final artists = _atLeast(2000 * shape.local / 100000, 40);
  final albums = _atLeast(8000 * shape.local / 100000, 40);
  final dupMod = shape.local * 3 ~/ 4 + 1;
  final src = await addSource(db, uid: 'src-bench', root: '/bench');
  await addMount(db, src, root: '/bench');
  final a = await addPluginSource(db, 'install-a');
  final b = await addPluginSource(db, 'install-b', removed: true);
  final gen = _Gen(artists: artists, albums: albums, dupMod: dupMod);

  await db.transaction(() async {
    final yearAgo = benchNow.subtract(const Duration(days: 365));
    final from = yearAgo.millisecondsSinceEpoch;
    // Added dates run from a year back to a few days ago over the local rows.
    final span = const Duration(days: 360).inMilliseconds;
    await gen.insertTracks(db, 'l', src, shape.local, 0, true, from, span);
    final remoteA = shape.remote ~/ 2;
    await gen.insertTracks(
      db,
      'ra',
      a.id,
      remoteA,
      shape.local,
      false,
      from,
      span,
    );
    await gen.insertTracks(
      db,
      'rb',
      b.id,
      shape.remote - remoteA,
      shape.local + remoteA,
      false,
      from,
      span,
    );
    await gen.insertNames(db, 'l', shape.local, 0, true);
    await gen.insertNames(db, 'ra', remoteA, shape.local, false);
    await gen.insertNames(
      db,
      'rb',
      shape.remote - remoteA,
      shape.local + remoteA,
      false,
    );
    await _plays(db, shape);
    if (shape.remoteInLibrary > 0) {
      await db.customStatement(
        'UPDATE tracks SET in_library = 1 WHERE id IN (SELECT id FROM tracks '
        "WHERE uid LIKE 'ra-%' ORDER BY id LIMIT ${shape.remoteInLibrary})",
      );
    }
    if (shape.excluded > 0) {
      await db.customStatement(
        'UPDATE tracks SET excluded_at = added_at WHERE id IN (SELECT id '
        "FROM tracks WHERE uid LIKE 'l-%' AND status = 'present' "
        'AND dup_hidden = 0 ORDER BY id LIMIT ${shape.excluded})',
      );
    }
  });
  return SeededLibrary(
    localSourceId: src,
    pluginSourceIds: [a.id, b.id],
    artists: artists,
    albums: albums,
    hasLibraryColumns: hasColumns,
  );
}

/// About 20k played songs: local ones with three plays each over two years,
/// a share of the remote rows, and the newest local songs this month.
Future<void> _plays(AppDatabase db, LibraryShape shape) async {
  final scale = shape.local / 100000;
  final localPlayed = _atLeast(15000 * scale, 10);
  final remotePlayed = _atLeast(5000 * scale, 5);
  final recent = _atLeast(2000 * scale, 5);
  final now = benchNow.millisecondsSinceEpoch;
  final twoYears = const Duration(days: 730).inMilliseconds;
  final month = const Duration(days: 20).inMilliseconds;

  Future<void> insert(String prefix, int songs, int per, int base, int span) =>
      db.customStatement(
        'WITH RECURSIVE k(i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM k '
        'WHERE i < ${per - 1}) '
        'INSERT INTO play_log (uid, track_id, played_at, device_id, skipped, '
        'updated_at) SELECT \'bp-$prefix-\' || t.id || \'-\' || k.i, t.id, '
        '$base + ((t.id * 104729000 + k.i * 790123457 + t.id * k.i * 99991) '
        "% $span), 'device-1', 0, 1 FROM (SELECT id FROM tracks WHERE uid "
        "LIKE '$prefix-%' ORDER BY id LIMIT $songs) t, k",
      );

  await insert('l', localPlayed, 3, now - twoYears, twoYears);
  await insert('ra', remotePlayed, 3, now - twoYears, twoYears);
  // Songs played this month, taken from the other end of the library.
  await db.customStatement(
    'INSERT INTO play_log (uid, track_id, played_at, device_id, skipped, '
    "updated_at) SELECT 'bp-r-' || id, id, ${now - month} + (id * 7919) % "
    "$month, 'device-1', 0, 1 FROM (SELECT id FROM tracks WHERE uid LIKE "
    "'l-%' AND status = 'present' ORDER BY id DESC LIMIT $recent)",
  );
}

/// SQL builders for one library: the formulas that tie a row number `g` to
/// its artist, album, genre and so on, so tracks and name rows agree.
class _Gen {
  _Gen({required this.artists, required this.albums, required this.dupMod});

  final int artists;
  final int albums;
  final int dupMod;

  // Cubed pseudo-random fraction: a few artists own thousands of songs, most
  // own a handful.
  static const _u = '((g * 7919) % 100003 / 100003.0)';
  String get _artist => 'CAST($_u * $_u * $_u * $artists AS INTEGER)';
  String get _album => '((g / 12) % $albums)';
  // Artist 0 and 1 own a fifth of the albums each (big album artists).
  String get _owner =>
      'CASE WHEN b % 5 = 0 THEN 0 WHEN b % 5 = 1 THEN 1 '
      'ELSE (b * 13) % $artists END';

  static String _key(String x) =>
      "char(97 + (($x) * 31) % 26) || 'rtist ' || ($x)";
  static String _name(String x) =>
      "char(65 + (($x) * 31) % 26) || 'rtist ' || ($x)";

  String _rows(int n, int base) =>
      'WITH RECURSIVE n(i, g) AS (SELECT 0, $base UNION ALL '
      'SELECT i + 1, g + 1 FROM n WHERE i < ${n - 1}), '
      'x AS (SELECT i, g, $_artist AS a, $_album AS b, '
      '(g * 13 + 7) % $artists AS a2 FROM n), '
      'y AS (SELECT *, $_owner AS o FROM x) ';

  Future<void> insertTracks(
    AppDatabase db,
    String prefix,
    int sourceId,
    int n,
    int base,
    bool local,
    int addedFrom,
    int addedSpan,
  ) {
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
      "ELSE '' END, ${_name('a')}, "
      "CASE WHEN g % 10 = 1 THEN NULL ELSE 'Album ' || b END, "
      '${_name('o')}, '
      "CASE g % 7 WHEN 0 THEN 'en' WHEN 1 THEN 'vi' WHEN 2 THEN 'ja' "
      "WHEN 3 THEN 'ko' WHEN 4 THEN 'zh' WHEN 5 THEN 'fr' ELSE NULL END, "
      "${_key('a')} || CASE WHEN g % 5 < 2 THEN ' ' || ${_key('a2')} "
      "ELSE '' END, "
      "CASE WHEN g % 10 = 1 THEN NULL ELSE ${_albumKey('b')} END, "
      "${_key('o')}, 'genre ' || (g % 50), "
      "CASE WHEN g % 10 = 1 THEN NULL ELSE ${_key('o')} END, "
      "CASE WHEN g % 10 = 1 THEN NULL ELSE ${_albumKey('b')} END, "
      "CASE WHEN g % 10 <= 1 THEN NULL ELSE 'cv' || b END, "
      '1 + g % 20, 1 + g % 3, '
      'CASE WHEN g % 11 = 0 THEN NULL ELSE 1970 + g % 55 END, '
      '30000 + (g * 7919) % 480000, 128000 + (g % 10) * 32000, '
      "CASE g % 4 WHEN 0 THEN 'flac' WHEN 1 THEN 'mp3' WHEN 2 THEN 'aac' "
      'ELSE NULL END, '
      "${local ? "'k' || (g % $dupMod)" : 'NULL'}, $status, "
      'CASE WHEN ($status) = \'missing\' THEN $added ELSE NULL END, '
      '${local ? 'CASE WHEN g % 50 = 3 THEN 1 ELSE 0 END' : '0'}, '
      '$added, $added FROM y',
    );
  }

  static String _albumKey(String b) =>
      "char(97 + ($b * 31) % 26) || 'lbum ' || $b";

  /// Artist, album-artist, genre and composer rows of the tracks inserted by
  /// [insertTracks] with the same arguments (found through their uid).
  Future<void> insertNames(
    AppDatabase db,
    String prefix,
    int n,
    int base,
    bool local,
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
      "SELECT t.id, ${_key('a')}, ${_name('a')}, 0",
    );
    // A second artist on two songs in five.
    await run(
      'track_artists',
      artistCols,
      "SELECT t.id, ${_key('a2')}, ${_name('a2')}, 1",
      'g % 5 < 2',
    );
    // Songs without an album have no owner row.
    await run(
      'track_album_artists',
      artistCols,
      "SELECT t.id, ${_key('o')}, ${_name('o')}, 0",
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
