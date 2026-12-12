import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/album_artist_queries.dart';
import 'package:kanaru/src/library/data/browse/song_ids_query.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';

import '../../database/support/test_db.dart';

/// Freezes the plans of the album-owner queries. The app never runs
/// `ANALYZE`, so the plan on a fresh database is the plan users get; every
/// query below is the production builder, so a change to it changes what is
/// checked.
const _albumKeyLookup =
    'SEARCH t USING INDEX tracks_album_key '
    '(album_artist_key=? AND album_title_key=?)';
const _ownedList = [
  'SEARCH aa USING COVERING INDEX sqlite_autoindex_track_album_artists_1 '
      '(artist_key=?)',
  'SEARCH x USING INTEGER PRIMARY KEY (rowid=?)',
];

Future<List<String>> _plan(
  AppDatabase db,
  ({String sql, List<Variable> vars}) q,
) async {
  final rows = await db
      .customSelect('EXPLAIN QUERY PLAN ${q.sql}', variables: q.vars)
      .get();
  return [for (final r in rows) r.read<String>('detail')];
}

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  test(
    'artist list: owner subqueries are driven from the owner rows',
    () async {
      final plan = await _plan(db, artistSummariesQuery());
      // CROSS JOIN keeps `track_album_artists` outermost in both subqueries; a
      // plain JOIN lets SQLite drive them from the visible tracks.
      for (final alias in ['oa', 'ca']) {
        expect(
          plan,
          contains(
            'SEARCH $alias USING COVERING INDEX '
            'sqlite_autoindex_track_album_artists_1 (artist_key=?)',
          ),
          reason: '$plan',
        );
      }
      for (final alias in ['o', 'c']) {
        expect(
          plan,
          contains('SEARCH $alias USING INTEGER PRIMARY KEY (rowid=?)'),
          reason: '$plan',
        );
      }
      // The one scan is the artist rows themselves; tracks are probed by
      // rowid and tested for `lib` there, never walked by status.
      expect(plan.where((d) => d.startsWith('SCAN')), [
        'SCAN ta USING INDEX sqlite_autoindex_track_artists_1',
      ], reason: '$plan');
      expect(
        plan.any((d) => d.contains('tracks_status')),
        isFalse,
        reason: '$plan',
      );
    },
  );

  test('own albums use the album key index, not the status index', () async {
    final plan = await _plan(db, albumSummariesQuery(ownedBy: 'a'));
    expect(plan.first, _albumKeyLookup, reason: '$plan');
    expect(plan, containsAll(_ownedList), reason: '$plan');
    expect(
      plan.any((d) => d.contains('tracks_status')),
      isFalse,
      reason: '$plan',
    );
  });

  test('appears-on albums use the album key index too', () async {
    final plan = await _plan(
      db,
      albumSummariesQuery(featuring: 'a', notOwnedBy: 'a'),
    );
    expect(plan.first, _albumKeyLookup, reason: '$plan');
    expect(plan, containsAll(_ownedList), reason: '$plan');
    expect(
      plan.any((d) => d.contains('tracks_status')),
      isFalse,
      reason: '$plan',
    );
  });

  test('songs of an album artist use the album key index', () async {
    const criteria = [
      SortCriterion.title,
      SortCriterion.artist,
      SortCriterion.album,
      SortCriterion.year,
      SortCriterion.dateAdded,
      SortCriterion.playCount,
      SortCriterion.duration,
      SortCriterion.trackNumber,
    ];
    for (final criterion in criteria) {
      final q = songIdsQuery(
        SongScope.albumArtist(ArtistKey('a')),
        SortOrder.by(criterion),
        '',
      );
      expect(q.sql, contains('ORDER BY'), reason: '$criterion');
      final plan = await _plan(db, q);
      expect(plan, contains(_albumKeyLookup), reason: '$criterion $plan');
      expect(plan, containsAll(_ownedList), reason: '$criterion $plan');
      expect(
        plan.any((d) => d.contains('tracks_status')),
        isFalse,
        reason: '$criterion $plan',
      );
    }
  });

  test('songIdsQuery keeps the statement text', () {
    final q = songIdsQuery(
      const SongScope.all(),
      SortOrder.by(SortCriterion.dateAdded, descending: true),
      '',
    );
    expect(
      q.sql,
      'SELECT t.id FROM tracks t WHERE t.lib = 1 '
      'ORDER BY +t.added_at DESC, t.title_sort, t.id',
    );
  });
}
