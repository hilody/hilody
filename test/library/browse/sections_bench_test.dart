// The bench reports its timings by printing; it is skipped unless
// SECTIONS_BENCH=1.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/song_ids_query.dart';
import 'package:kanaru/src/library/data/browse/song_sections_query.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';

import '../../database/support/test_db.dart';
import '../home/data/home_fixture.dart';

/// Local benchmark, not a CI gate: `SECTIONS_BENCH=1 flutter test <this
/// file>`. 100k songs; target for the group query is 100 ms (median,
/// in-memory database on Linux), also timed on a WAL file database. The id
/// query is timed with and without the `#` rank term of its name orders.
/// It prints, it asserts nothing: timings on a shared machine are noisy.
/// `added_at` of the fixture is five minutes apart, a worst case for the
/// 15-minute blocks (about 35 000 groups).
final _on = Platform.environment['SECTIONS_BENCH'] == '1';

const _songs = 100000;
const _runs = 7;

/// Median of [_runs] runs of [body], in milliseconds.
Future<double> median(Future<void> Function() body) async {
  await body(); // warm up the page cache and the statement
  final us = <int>[];
  for (var i = 0; i < _runs; i++) {
    final sw = Stopwatch()..start();
    await body();
    us.add(sw.elapsedMicroseconds);
  }
  us.sort();
  return us[_runs ~/ 2] / 1000;
}

/// The id query without the `#` rank term (the order before it existed).
String _withoutRank(String sql) => sql.replaceAll(
  RegExp(
    r"\(CASE WHEN substr\(t\.\w+,1,1\) BETWEEN 'a' AND 'z' "
    r'THEN 1 ELSE 0 END\)( DESC)?, ',
  ),
  '',
);

Future<void> _seed(AppDatabase db) async {
  final src = await addSource(db);
  await bulkTracks(
    db,
    src,
    _songs,
    prefix: 'b',
    addedBase: DateTime(2024).millisecondsSinceEpoch,
    addedStep: 300000,
  );
  // Names over a-z plus a few # starts; 40 % of songs have no album.
  await db.customStatement('''
UPDATE tracks SET
  title_sort = CASE WHEN id % 50 = 0 THEN '1' ELSE char(97 + (id * 7919) % 26) END || id,
  artist_search = char(97 + (id * 104729) % 26) || 'artist' || (id % 3000),
  album_search = CASE WHEN id % 5 < 2 THEN NULL
    ELSE char(97 + (id * 31) % 26) || 'album' || (id % 9000) END,
  year = CASE WHEN id % 11 = 0 THEN NULL ELSE 1970 + id % 55 END,
  duration_ms = 30000 + (id * 7919) % 480000,
  disc_no = 1 + id % 3
''');
  // Play counts from 1 to 120 for one song in 50.
  await db.customStatement(
    'WITH RECURSIVE k(i) AS (SELECT 0 UNION ALL SELECT i + 1 FROM k '
    'WHERE i < 119) '
    'INSERT INTO play_log (uid, track_id, played_at, device_id, skipped, '
    "updated_at) SELECT 'pb-' || t.id || '-' || k.i, t.id, 1000 + k.i, "
    "'device-1', 0, 1000 + k.i FROM (SELECT id FROM tracks WHERE id % 50 = 0) "
    't, k WHERE k.i <= (t.id / 50) % 120',
  );
}

Future<void> _measure(String label, AppDatabase db) async {
  const all = SongScope.all();
  final sections = <String, SortOrder>{
    'title': SortOrder.by(SortCriterion.title),
    'artist': SortOrder.by(SortCriterion.artist),
    'dateAdded': SortOrder.by(SortCriterion.dateAdded),
    'playCount': SortOrder.by(SortCriterion.playCount, descending: true),
    'duration': SortOrder.by(SortCriterion.duration),
    'year': SortOrder.by(SortCriterion.year),
  };
  for (final e in sections.entries) {
    final ms = await median(() => songSections(db, all, e.value, ''));
    final groups = (await songSections(db, all, e.value, '')).runs.length;
    print(
      '[$label] sections by ${e.key}: ${ms.toStringAsFixed(1)} ms '
      '($groups runs)',
    );
  }
  final both = await median(
    () => songListData(db, all, sections['title']!, ''),
  );
  print(
    '[$label] ids + sections (title) in one transaction: '
    '${both.toStringAsFixed(1)} ms',
  );
}

Future<void> _rankCost(String label, AppDatabase db) async {
  for (final by in [SortCriterion.title, SortCriterion.artist]) {
    final q = songIdsQuery(const SongScope.all(), SortOrder.by(by), '');
    final bare = _withoutRank(q.sql);
    expect(bare, isNot(q.sql), reason: 'the rank term is in the SQL');
    final with_ = await median(() => db.customSelect(q.sql).get());
    final without = await median(() => db.customSelect(bare).get());
    print(
      '[$label] ids by ${by.name}: with rank ${with_.toStringAsFixed(1)} '
      'ms, without ${without.toStringAsFixed(1)} ms '
      '(${((with_ / without - 1) * 100).toStringAsFixed(0)} %)',
    );
  }
}

void main() {
  test(
    'sections and rank cost at 100k, in-memory database',
    () async {
      final db = openTestDb();
      addTearDown(db.close);
      await _seed(db);
      await _measure('memory', db);
      await _rankCost('memory', db);
    },
    skip: _on ? false : 'set SECTIONS_BENCH=1',
    timeout: const Timeout(Duration(minutes: 10)),
  );

  test(
    'sections and rank cost at 100k, WAL file database',
    () async {
      final dir = Directory.systemTemp.createTempSync('sections-bench');
      addTearDown(() => dir.deleteSync(recursive: true));
      final db = AppDatabase(
        NativeDatabase(
          File('${dir.path}/bench.db'),
          setup: configureConnection,
        ),
      );
      addTearDown(db.close);
      await _seed(db);
      final mode = await db.customSelect('PRAGMA journal_mode').getSingle();
      expect(mode.data.values.single, 'wal');
      await _measure('wal file', db);
      await _rankCost('wal file', db);
    },
    skip: _on ? false : 'set SECTIONS_BENCH=1',
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
