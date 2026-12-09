import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/home/home_sql.dart';

import '../../../database/support/test_db.dart';
import 'home_fixture.dart';

/// What each Home statement's plan must (and must not) contain. The app never
/// runs `ANALYZE`, so every statement is checked as it stands and again after
/// an `ANALYZE`.
/// A scan of `tracks` or `play_log`, under its name or the alias the SQL gives.
final _scanTracks = RegExp(r'^SCAN (t|tracks)( |$)');
final _scanLog = RegExp(r'^SCAN (p|play_log)( |$)');

void main() {
  late AppDatabase db;

  setUp(() async {
    db = openTestDb();
    final src = await addSource(db);
    final plugin = await addPluginSource(db, 'install-a');
    await bulkTracks(db, src, 600, prefix: 'l', addedBase: 10000);
    await bulkPlays(db, 'l', playedBase: 100000);
    await db.customStatement(
      "UPDATE tracks SET album_artist_key = 'a' || (id % 20), "
      "album_title_key = 'b' || (id % 40) WHERE uid LIKE 'l-%'",
    );
    await db.customStatement(
      'INSERT INTO track_artists (track_id, artist_key, artist_name, '
      "position) SELECT id, 'a' || (id % 20), 'A', 0 FROM tracks "
      "WHERE uid LIKE 'l-%'",
    );
    await addRemoteTrack(db, plugin, 'x1', at: 20000);
    await bulkTracks(
      db,
      plugin.id,
      200,
      prefix: 'r',
      status: TrackStatus.remote,
    );
    await bulkPlays(db, 'rm', playedBase: 200000);
  });
  tearDown(() => db.close());

  Future<List<String>> plan(String key) async {
    final s = homeStatements[key]!;
    final rows = await db
        .customSelect(
          'EXPLAIN QUERY PLAN ${s.sql}',
          variables: [
            for (var i = 0; i < s.vars; i++) Variable.withInt(1000 + i),
          ],
        )
        .get();
    return [for (final r in rows) r.read<String>('detail')];
  }

  /// [pattern] → the detail lines of [key] must (or must not) match.
  final rules = <String, ({List<RegExp> has, List<RegExp> hasNot})>{
    'recent': (
      has: [
        RegExp(r'^(SEARCH|SCAN) \w+ USING (COVERING )?INDEX play_stats_last'),
      ],
      hasNot: [_scanTracks, _scanLog],
    ),
    'memories': (
      has: [RegExp(r'^SEARCH \w+ USING (COVERING )?INDEX play_log_played_at')],
      hasNot: [_scanTracks, _scanLog],
    ),
    'added': (
      has: [RegExp(r'USING (COVERING )?INDEX tracks_added_at')],
      hasNot: [RegExp(r'TEMP B-TREE FOR ORDER BY'), _scanLog],
    ),
    'newest': (
      has: [RegExp(r'USING (COVERING )?INDEX tracks_added_at')],
      hasNot: [RegExp(r'TEMP B-TREE FOR ORDER BY')],
    ),
    'oldest': (
      has: [RegExp(r'USING (COVERING )?INDEX tracks_added_at')],
      hasNot: [RegExp(r'TEMP B-TREE FOR ORDER BY')],
    ),
    'albums': (
      has: [RegExp(r'play_stats_last')],
      hasNot: [_scanTracks, _scanLog],
    ),
    'artists': (
      has: [RegExp(r'play_stats_last')],
      hasNot: [_scanTracks, _scanLog],
    ),
  };

  void check(String when) {
    for (final entry in rules.entries) {
      test('${entry.key} $when', () async {
        if (when == 'after ANALYZE') await db.customStatement('ANALYZE');
        final details = await plan(entry.key);
        final reason = details.join('\n');
        for (final p in entry.value.has) {
          expect(details.any(p.hasMatch), isTrue, reason: '$p in:\n$reason');
        }
        for (final p in entry.value.hasNot) {
          expect(details.any(p.hasMatch), isFalse, reason: '$p in:\n$reason');
        }
      });
    }
  }

  check('without statistics');
  check('after ANALYZE');

  test('every statement is covered by a rule or is the has-tracks probe', () {
    expect(homeStatements.keys.toSet().difference(rules.keys.toSet()), {
      'hasTracks',
    });
  });

  test('the added-days probe reads the added_at index', () async {
    final rows = await db
        .customSelect(
          'EXPLAIN QUERY PLAN $homeAddedDaysSql',
          variables: [Variable.withString('[[1,2]]')],
        )
        .get();
    final details = [for (final r in rows) r.read<String>('detail')].join('\n');
    expect(details, contains('tracks_added_at'));
    expect(details.split('\n').any(_scanTracks.hasMatch), isFalse);
  });
}
