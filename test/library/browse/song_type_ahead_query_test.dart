import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/song_ids_query.dart';
import 'package:kanaru/src/library/data/browse/song_type_ahead_query.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';

import '../../database/support/test_db.dart';
import 'support/library_fixture.dart';

void main() {
  late AppDatabase db;
  late int src;

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    src = await addSource(db);
  });

  Future<int> add(
    String locator, {
    String? title,
    List<String> artists = const [],
    String? album,
    int? year,
    int? durationMs,
  }) => addLibraryTrack(
    db,
    source: src,
    locator: locator,
    title: title,
    artists: artists,
    album: album,
    year: year,
    durationMs: durationMs,
  );

  const all = SongScope.all();
  SortOrder asc(SortCriterion c) => SortOrder.by(c);
  SortOrder desc(SortCriterion c) => SortOrder.by(c, descending: true);

  Future<int?> jump(
    SortOrder sort,
    String prefix, {
    SongScope scope = all,
    String filter = '',
  }) async => (await songTypeAhead(db, scope, sort, filter, prefix))?.value;

  test('folds accents: "da" finds "Đà Lạt"', () async {
    await add('a.flac', title: 'Alpha');
    final dalat = await add('d.flac', title: 'Đà Lạt');
    await add('z.flac', title: 'Zeta');
    expect(await jump(asc(SortCriterion.title), 'da'), dalat);
    expect(await jump(asc(SortCriterion.title), 'DÀ L'), dalat);
  });

  test('returns the first match in the current order, asc and desc', () async {
    final s1 = await add('1.flac', title: 'Shape of You');
    final s2 = await add('2.flac', title: 'Shake It Off');
    await add('3.flac', title: 'Blinding Lights');
    expect(await jump(asc(SortCriterion.title), 'sha'), s2);
    expect(await jump(desc(SortCriterion.title), 'sha'), s1);
    expect(await jump(asc(SortCriterion.title), 'shap'), s1);
  });

  test('no match and an empty prefix give null', () async {
    await add('a.flac', title: 'Alpha');
    expect(await jump(asc(SortCriterion.title), 'q'), isNull);
    expect(await jump(asc(SortCriterion.title), ''), isNull);
    expect(await jump(asc(SortCriterion.title), '  '), isNull);
  });

  test('artist and album sorts compare their own column', () async {
    final a = await add('a.flac', title: 'Zed', artists: ['Adele'], album: 'X');
    final b = await add('b.flac', title: 'Abc', artists: ['Muse'], album: 'Cc');
    expect(await jump(asc(SortCriterion.artist), 'mu'), b);
    expect(await jump(asc(SortCriterion.artist), 'ad'), a);
    expect(await jump(asc(SortCriterion.album), 'c'), b);
    // The title "Abc" does not match under an artist sort.
    expect(await jump(asc(SortCriterion.artist), 'ab'), isNull);
  });

  test('number and date sorts type against the title', () async {
    final b = await add('b.flac', title: 'Beta', year: 1999);
    await add('a.flac', title: 'Alpha', year: 2020);
    for (final c in [
      SortCriterion.year,
      SortCriterion.dateAdded,
      SortCriterion.playCount,
      SortCriterion.duration,
    ]) {
      expect(await jump(asc(c), 'be'), b, reason: c.name);
    }
  });

  test('filter and scope narrow the candidates', () async {
    await add('1.flac', title: 'Sun', artists: ['Mia']);
    final other = await add('2.flac', title: 'Sunset', artists: ['Leo']);
    expect(await jump(asc(SortCriterion.title), 'sun', filter: 'set'), other);
    expect(
      await jump(
        asc(SortCriterion.title),
        'sunset',
        scope: SongScope.artist(ArtistKey('mia')),
      ),
      isNull,
    );
    expect(
      await jump(
        asc(SortCriterion.title),
        'sun',
        scope: SongScope.artist(ArtistKey('leo')),
      ),
      other,
    );
  });

  test('a digit prefix finds the # block, first in A to Z', () async {
    final one = await add('1.flac', title: '1999');
    await add('2.flac', title: '2 Become 1');
    await add('3.flac', title: 'Alpha');
    expect(await jump(asc(SortCriterion.title), '1'), one);
  });

  test('user text is bound, never part of the SQL', () {
    final q = songTypeAheadQuery(
      all,
      asc(SortCriterion.title),
      '',
      "x'; DROP TABLE tracks; --",
    )!;
    expect(q.sql, isNot(contains('DROP')));
    expect(q.sql, endsWith('LIMIT 1'));
  });

  test('uses the list ORDER BY verbatim', () {
    final sort = desc(SortCriterion.artist);
    final q = songTypeAheadQuery(all, sort, '', 'a')!;
    expect(q.sql, contains('ORDER BY ${songOrderBy(sort)} LIMIT 1'));
  });
}
