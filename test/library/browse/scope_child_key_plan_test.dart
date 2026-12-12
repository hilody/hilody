import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/album_artist_queries.dart';
import 'package:kanaru/src/library/data/browse/detail_queries.dart';
import 'package:kanaru/src/library/data/browse/menu_queries.dart';
import 'package:kanaru/src/library/data/browse/scope_sql.dart';
import 'package:kanaru/src/library/data/browse/song_ids_query.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';

import '../../database/support/test_db.dart';

/// Freezes the plans of the artist, genre and composer scopes. The app never
/// runs `ANALYZE`, so on a fresh database SQLite would otherwise read every
/// visible track through the visible-track index and test the child-table key per
/// row (24-27 ms at 100k tracks instead of 0.8 ms). Every query below is a
/// production builder, so reverting the `+lib` hint fails them.
final _scopes = <String, ({SongScope scope, String lookup})>{
  'artist': (
    scope: SongScope.artist(ArtistKey('a')),
    lookup:
        'SEARCH track_artists USING COVERING INDEX '
        'sqlite_autoindex_track_artists_1 (artist_key=?)',
  ),
  'genre': (
    scope: const SongScope.genre('g'),
    lookup: 'SEARCH track_genres USING PRIMARY KEY (genre_key=?)',
  ),
  'composer': (
    scope: SongScope.composer(ArtistKey('c')),
    lookup:
        'SEARCH track_composers USING COVERING INDEX '
        'sqlite_autoindex_track_composers_1 (composer_key=?)',
  ),
};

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

  void expectChildDriven(List<String> plan, String lookup, String label) {
    expect(plan, contains(lookup), reason: '$label $plan');
    expect(plan.where((d) => d.startsWith('SEARCH t ')), [
      'SEARCH t USING INTEGER PRIMARY KEY (rowid=?)',
    ], reason: '$label: tracks reached by rowid, not by status: $plan');
    expect(
      plan.any((d) => d.contains('tracks_status')),
      isFalse,
      reason: '$label $plan',
    );
  }

  for (final MapEntry(key: name, value: s) in _scopes.entries) {
    test('$name songs are driven from the child-table key', () async {
      for (final criterion in [
        SortCriterion.title,
        SortCriterion.dateAdded,
        SortCriterion.playCount,
      ]) {
        final q = songIdsQuery(s.scope, SortOrder.by(criterion), '');
        expectChildDriven(await _plan(db, q), s.lookup, '$name $criterion');
      }
      final filtered = songIdsQuery(
        s.scope,
        SortOrder.by(SortCriterion.title),
        'x',
      );
      expectChildDriven(await _plan(db, filtered), s.lookup, '$name filter');
    });

    test('$name count, totals and folders are driven from the key', () async {
      expectChildDriven(
        await _plan(db, songCountQuery(s.scope)),
        s.lookup,
        '$name count',
      );
      expectChildDriven(
        await _plan(db, groupTotalsQuery(s.scope)),
        s.lookup,
        '$name totals',
      );
      expectChildDriven(
        await _plan(db, foldersOfQuery(s.scope)),
        s.lookup,
        '$name folders',
      );
    });

    test('$name album and artist lists are driven from the key', () async {
      expectChildDriven(
        await _plan(db, albumSummariesQuery(scope: s.scope, newestFirst: true)),
        s.lookup,
        '$name albums',
      );
      expectChildDriven(
        await _plan(db, artistSummariesQuery(scope: s.scope)),
        s.lookup,
        '$name artists',
      );
    });
  }

  test('scopes without a short key list keep the visible-track index', () {
    for (final scope in [
      const SongScope.all(),
      const SongScope.language('en'),
      SongScope.album(AlbumKey('a', 't')),
    ]) {
      expect(scopedVisibleWhere(scope).sql, startsWith('t.lib = 1'));
    }
    for (final scope in _scopes.values.map((s) => s.scope)) {
      expect(scopedVisibleWhere(scope).sql, startsWith('+t.lib = 1'));
    }
  });

  test(
    'folders of an album or a language are driven by their own key',
    () async {
      final album = await _plan(
        db,
        foldersOfQuery(SongScope.album(AlbumKey('a', 't'))),
      );
      expect(album.where((d) => d.startsWith('SEARCH t ')), [
        'SEARCH t USING INDEX tracks_album_key '
            '(album_artist_key=? AND album_title_key=?)',
      ], reason: '$album');
      final language = await _plan(
        db,
        foldersOfQuery(const SongScope.language('en')),
      );
      expect(language.where((d) => d.startsWith('SEARCH t ')), [
        'SEARCH t USING INDEX tracks_language (language=?)',
      ], reason: '$language');
    },
  );

  test(
    'folders of a scope read local files and keep the status index',
    () async {
      final all = await _plan(db, foldersOfQuery(const SongScope.all()));
      expect(all.where((d) => d.startsWith('SEARCH t ')), [
        'SEARCH t USING INDEX tracks_status (status=?)',
      ], reason: '$all');
      expect(
        foldersOfQuery(const SongScope.all()).sql,
        contains("t.status = 'present'"),
      );
    },
  );
}
