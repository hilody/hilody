import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/album_artist_queries.dart';
import 'package:kanaru/src/library/data/browse/genre_language_queries.dart';
import 'package:kanaru/src/library/data/browse/song_ids_query.dart';
import 'package:kanaru/src/library/data/library_overview_query.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';

import '../../database/support/test_db.dart';

/// Freezes the plans of the whole-library reads. Every statement is the
/// production builder, and none of them may walk `tracks_status`,
/// `tracks_added_at` or `tracks_language`: those read every wide row in the
/// order of their key.
void main() {
  late AppDatabase db;
  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  Future<List<String>> plan(
    String sql, [
    List<Variable> vars = const [],
  ]) async => [
    for (final r
        in await db
            .customSelect('EXPLAIN QUERY PLAN $sql', variables: vars)
            .get())
      r.read<String>('detail'),
  ];

  const visibleSorted = [
    'SCAN t USING INDEX tracks_visible',
    'USE TEMP B-TREE FOR ORDER BY',
  ];

  test('the song list by title reads the visible rows and sorts', () async {
    final q = songIdsQuery(
      const SongScope.all(),
      SortOrder.by(SortCriterion.title),
      '',
    );
    expect(await plan(q.sql, q.vars), visibleSorted);
  });

  test('the song list by date added does not walk the date index', () async {
    for (final descending in [false, true]) {
      final q = songIdsQuery(
        const SongScope.all(),
        SortOrder.by(SortCriterion.dateAdded, descending: descending),
        '',
      );
      expect(await plan(q.sql, q.vars), visibleSorted, reason: '$descending');
    }
  });

  test('languages group the visible rows in a temp b-tree', () async {
    expect(await plan(languageSummariesSql), [
      'SCAN t USING INDEX tracks_visible',
      'USE TEMP B-TREE FOR GROUP BY',
    ]);
  });

  test('the whole-library albums are driven by the album key index', () async {
    final q = albumSummariesQuery();
    final p = await plan(q.sql, q.vars);
    expect(
      p.first,
      'SEARCH t USING INDEX tracks_album_key (album_artist_key>?)',
    );
    expect(p.any((d) => d.contains('tracks_status')), isFalse, reason: '$p');
  });

  test('the duration total reads the visible rows once', () async {
    expect(await plan(overviewDurationSql), [
      'SCAN t USING INDEX tracks_visible',
    ]);
  });
}
