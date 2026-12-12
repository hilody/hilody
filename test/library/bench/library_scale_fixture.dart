import 'package:kanaru/src/database/database.dart';

import '../../database/support/test_db.dart';
import '../home/data/home_fixture.dart';
import 'library_scale_sql.dart';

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
    this.nominal = 100000,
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

  /// The size the pools (artists, albums, duplicates) and the plays follow,
  /// the same for every shape so two shapes differ only in the rows that
  /// the comparison is about.
  final int nominal;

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
          nominal: _atLeast(nominal * factor, 50),
        );

  /// [base] rows at the nominal size, scaled with it.
  int ofNominal(int base) => _atLeast(base * nominal / 100000, 2);
}

int _atLeast(double v, int min) => v.round() < min ? min : v.round();

/// What [seedLibraryScale] made.
class SeededLibrary {
  const SeededLibrary({
    required this.localSourceId,
    required this.pluginSourceIds,
    required this.hasLibraryColumns,
  });

  final int localSourceId;
  final List<int> pluginSourceIds;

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
/// text (through the normal triggers); a few artists own thousands of songs.
/// Remote rows share the artist and album key pools, so an artist page reads
/// both. `play_log` has plays of local and remote songs, some of them this
/// month and some a year ago, so every Home shelf has rows; half of the
/// played remote rows are the ones S1 puts in the Library, half are not.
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
  final gen = LibrarySql(
    artists: shape.ofNominal(2000),
    albums: shape.ofNominal(8000),
    dupMod: shape.nominal * 3 ~/ 4 + 1,
  );
  final src = await addSource(db, uid: 'src-bench', root: '/bench');
  await addMount(db, src, root: '/bench');
  final a = await addPluginSource(db, 'install-a');
  final b = await addPluginSource(db, 'install-b', removed: true);
  final from = benchNow
      .subtract(const Duration(days: 365))
      .millisecondsSinceEpoch;
  // Added dates run from a year back to a few days ago over each source.
  final span = const Duration(days: 360).inMilliseconds;
  final remoteA = shape.remote ~/ 2;
  final remoteB = shape.remote - remoteA;

  await db.transaction(() async {
    await gen.insertTracks(
      db,
      'l',
      src,
      shape.local,
      0,
      local: true,
      addedFrom: from,
      addedSpan: span,
    );
    await gen.insertTracks(
      db,
      'ra',
      a.id,
      remoteA,
      shape.local,
      local: false,
      addedFrom: from,
      addedSpan: span,
    );
    await gen.insertTracks(
      db,
      'rb',
      b.id,
      remoteB,
      shape.local + remoteA,
      local: false,
      addedFrom: from,
      addedSpan: span,
    );
    await gen.insertNames(db, 'l', shape.local, 0);
    await gen.insertNames(db, 'ra', remoteA, shape.local);
    await gen.insertNames(db, 'rb', remoteB, shape.local + remoteA);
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
    hasLibraryColumns: hasColumns,
  );
}

/// About 20k played songs at the nominal size: local ones with three plays
/// each over two years, remote ones (half from the first rows, which S1 puts
/// in the Library, half from rows after them), and the newest local songs
/// this month.
Future<void> _plays(AppDatabase db, LibraryShape shape) async {
  final now = benchNow.millisecondsSinceEpoch;
  final twoYears = const Duration(days: 730).inMilliseconds;
  final month = const Duration(days: 20).inMilliseconds;

  Future<void> insert(
    String prefix,
    int songs,
    int offset,
    int per,
    int base,
    int span,
  ) => db.customStatement(
    'WITH RECURSIVE k(i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM k '
    'WHERE i < ${per - 1}) '
    'INSERT INTO play_log (uid, track_id, played_at, device_id, skipped, '
    "updated_at) SELECT 'bp-$prefix-$offset-' || t.id || '-' || k.i, t.id, "
    '$base + ((t.id * 104729000 + k.i * 790123457 + t.id * k.i * 99991) '
    "% $span), 'device-1', 0, 1 FROM (SELECT id FROM tracks WHERE uid "
    "LIKE '$prefix-%' ORDER BY id LIMIT $songs OFFSET $offset) t, k",
  );

  final remotePlayed = shape.ofNominal(2500);
  await insert('l', shape.ofNominal(15000), 0, 3, now - twoYears, twoYears);
  await insert('ra', remotePlayed, 0, 3, now - twoYears, twoYears);
  await insert(
    'ra',
    remotePlayed,
    shape.ofNominal(5000),
    3,
    now - twoYears,
    twoYears,
  );
  // Songs played this month, taken from the other end of the library.
  await db.customStatement(
    'INSERT INTO play_log (uid, track_id, played_at, device_id, skipped, '
    "updated_at) SELECT 'bp-r-' || id, id, ${now - month} + (id * 7919) % "
    "$month, 'device-1', 0, 1 FROM (SELECT id FROM tracks WHERE uid LIKE "
    "'l-%' AND status = 'present' ORDER BY id DESC LIMIT "
    '${shape.ofNominal(2000)})',
  );
}
