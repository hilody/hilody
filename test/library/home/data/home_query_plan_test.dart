import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/album_artist_queries.dart';
import 'package:kanaru/src/library/data/home/home_sql.dart';

import '../../../database/support/test_db.dart';
import 'home_fixture.dart';
import 'home_scale_fixture.dart';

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
      prefix: 'rm',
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

  for (final stats in [false, true]) {
    test(
      'artists: songs through tracks_visible, online songs through '
      'tracks_online_library, no wide row (${stats ? 'after ANALYZE' : 'without statistics'})',
      () async {
        if (stats) await db.customStatement('ANALYZE');
        final details = await plan('artists');
        final reason = details.join('\n');
        expect(
          details.any(
            RegExp(r'^SEARCH t USING COVERING INDEX tracks_visible').hasMatch,
          ),
          isTrue,
          reason: reason,
        );
        expect(
          details.any(
            RegExp(r'USING COVERING INDEX tracks_online_library').hasMatch,
          ),
          isTrue,
          reason: reason,
        );
        expect(
          details.any(
            RegExp(r'^SEARCH t USING (INTEGER PRIMARY KEY|INDEX)').hasMatch,
          ),
          isFalse,
          reason: reason,
        );
      },
    );
  }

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

  group('the card numbers of a key list', () {
    late AppDatabase big;

    // Enough songs and albums that the key list, not a scan, is the cheap way
    // in (a few hundred rows make the planner take either).
    setUp(() async {
      big = openTestDb();
      await seedScale(
        big,
        library: 20000,
        remote: 10,
        played: 100,
        perTrack: 1,
        now: DateTime(2026, 12, 9),
      );
    });
    tearDown(() => big.close());

    Future<String> explain(({String sql, List<Variable> vars}) q) async {
      final rows = await big
          .customSelect('EXPLAIN QUERY PLAN ${q.sql}', variables: q.vars)
          .get();
      return [for (final r in rows) r.read<String>('detail')].join('\n');
    }

    for (final stats in [false, true]) {
      final when = stats ? 'after ANALYZE' : 'without statistics';
      test(
        'albums of keys: no scan of tracks, no status index ($when)',
        () async {
          if (stats) await big.customStatement('ANALYZE');
          final text = await explain(
            albumSummariesQuery(
              onlyPairs: [
                ['aa1', 'al1'],
                ['aa2', 'al2'],
              ],
            ),
          );
          expect(
            text.split('\n').any(_scanTracks.hasMatch),
            isFalse,
            reason: text,
          );
          expect(
            text,
            isNot(contains('USING INDEX tracks_status')),
            reason: text,
          );
          expect(text, contains('json_each'), reason: text);
        },
      );

      test(
        'artists of keys: no scan of tracks, no status index ($when)',
        () async {
          if (stats) await big.customStatement('ANALYZE');
          final text = await explain(
            artistSummariesQuery(onlyKeys: ['ar1', 'ar2']),
          );
          expect(
            text.split('\n').any(_scanTracks.hasMatch),
            isFalse,
            reason: text,
          );
          expect(
            text,
            isNot(contains('USING INDEX tracks_status')),
            reason: text,
          );
          expect(text, contains('json_each'), reason: text);
        },
      );

      test(
        'artist cards: keys drive it, songs through tracks_visible ($when)',
        () async {
          if (stats) await big.customStatement('ANALYZE');
          final text = await explain(artistCardsQuery(['ar1', 'ar2']));
          final lines = text.split('\n');
          expect(lines.any(_scanTracks.hasMatch), isFalse, reason: text);
          expect(text, contains('json_each'), reason: text);
          // The count probe reads only the small index; the cover lookup
          // (`c`) needs the wide row, so it is not covering.
          expect(
            lines,
            contains(
              'SEARCH t USING COVERING INDEX tracks_visible (id=? AND rowid=?)',
            ),
            reason: text,
          );
          expect(text, isNot(contains('tracks_status')), reason: text);
        },
      );
    }
  });
}
