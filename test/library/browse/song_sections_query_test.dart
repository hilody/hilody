import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/song_ids_query.dart';
import 'package:kanaru/src/library/data/browse/song_sections_query.dart';
import 'package:kanaru/src/library/domain/browse/list_sections.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/section_keys.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';
import 'support/library_fixture.dart';

const _titles = [
  'Apple',
  'apple pie',
  'Banana',
  'Đào',
  'Zed',
  '1999',
  '(Intro)',
  '夜に駆ける',
  '😀 party',
  'Ơi bạn',
];
const _artists = ['Mia', 'Abe', 'Zoe', '米津玄師', 'Đen'];
const _albums = ['Al', 'Abbey', '夜', 'Zed'];
final _day = const Duration(days: 1).inMilliseconds;

void main() {
  late AppDatabase db;
  late int src;

  /// 40 tracks spread over every column the criteria read; some NULLs.
  Future<void> seed() async {
    for (var i = 0; i < 40; i++) {
      final id = await addLibraryTrack(
        db,
        source: src,
        locator: '${i < 20 ? 'dir/' : ''}t$i.flac',
        title: '${_titles[i % _titles.length]} $i',
        artists: i % 7 == 6 ? const [] : [_artists[i % _artists.length]],
        album: i % 5 == 4 ? null : _albums[i % _albums.length],
        year: i % 6 == 5 ? null : 1990 + (i % 4) * 7,
        durationMs: i % 8 == 7 ? null : 30000 + i * 17000,
        discNo: i % 9 == 8 ? null : 1 + i % 3,
        trackNo: i,
        addedAt: DateTime(2025, 1, 5).millisecondsSinceEpoch + i * 9 * _day,
      );
      if (i % 4 != 0) await addPlays(db, id, [1, 3, 12, 60, 120][i % 5]);
    }
  }

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    src = await addSource(db);
    await seed();
  });

  /// Every raw column a bucket reads, by track id.
  Future<Map<int, Map<String, Object?>>> rawColumns() async {
    final rows = await db
        .customSelect(
          'SELECT t.id, t.title_sort, t.artist_search, t.album_search, '
          't.year, t.added_at, t.duration_ms, t.disc_no, '
          'coalesce(ps.play_count, 0) AS plays FROM tracks t '
          'LEFT JOIN play_stats ps ON ps.track_id = t.id',
        )
        .get();
    return {for (final r in rows) r.read<int>('id'): r.data};
  }

  String? first(Object? text) {
    final s = text as String?;
    return s == null || s.isEmpty ? s : String.fromCharCode(s.runes.first);
  }

  /// The group of one row, from its own columns, never from the query.
  SectionKey keyOfRow(SortCriterion c, Map<String, Object?> raw) {
    final bucket = switch (c) {
      SortCriterion.title => first(raw['title_sort']),
      SortCriterion.artist => first(raw['artist_search']),
      SortCriterion.album => first(raw['album_search']),
      SortCriterion.year => raw['year'],
      SortCriterion.dateAdded => (raw['added_at']! as int) ~/ addedAtBlockMs,
      SortCriterion.playCount => raw['plays'],
      SortCriterion.duration =>
        raw['duration_ms'] == null
            ? null
            : (raw['duration_ms']! as int) ~/ 60000,
      SortCriterion.trackNumber => raw['disc_no'],
      _ => throw ArgumentError(c),
    };
    return keyOfBucket(c, bucket);
  }

  List<SectionKey> expand(ListSections s) => [
    for (final run in s.runs)
      for (var i = 0; i < run.count; i++) run.key,
  ];

  void expectTiled(ListSections s, int n) {
    var at = 0;
    for (final run in s.runs) {
      expect(run.firstIndex, at);
      expect(run.count, greaterThan(0));
      at += run.count;
    }
    expect(at, n);
    expect(s.total, n);
  }

  final scopes = <String, SongScope>{
    'all': const SongScope.all(),
    'album': SongScope.album(AlbumKey('mia', 'al')),
    'artist': SongScope.artist(ArtistKey('mia')),
    'folder': SongScope.folder(1, 'dir'),
  };

  for (final criterion in [
    SortCriterion.title,
    SortCriterion.artist,
    SortCriterion.album,
    SortCriterion.year,
    SortCriterion.dateAdded,
    SortCriterion.playCount,
    SortCriterion.duration,
    SortCriterion.trackNumber,
  ]) {
    for (final desc in [false, true]) {
      test('${criterion.name} ${desc ? 'desc' : 'asc'}: each row sits in the '
          'run of its own key, runs tile the ids', () async {
        final raw = await rawColumns();
        final sort = SortOrder.by(criterion, descending: desc);
        for (final MapEntry(key: name, value: scope) in scopes.entries) {
          for (final filter in ['', 'e']) {
            final label = '$name filter "$filter"';
            final data = await songListData(db, scope, sort, filter);
            expect(data.ids, isNotEmpty, reason: label);
            expectTiled(data.sections, data.ids.length);
            expect(expand(data.sections), [
              for (final id in data.ids) keyOfRow(criterion, raw[id.value]!),
            ], reason: label);
          }
        }
      });
    }
  }

  test('a later criterion does not change the runs of the first', () async {
    final raw = await rawColumns();
    final sort = SortOrder([
      const SortSpec(SortCriterion.artist),
      const SortSpec(SortCriterion.playCount, descending: true),
    ]);
    final data = await songListData(db, const SongScope.all(), sort, '');
    expect(expand(data.sections), [
      for (final id in data.ids) keyOfRow(SortCriterion.artist, raw[id.value]!),
    ]);
  });

  test('ids and sections are the same rows as songIds', () async {
    final sort = SortOrder.by(SortCriterion.year);
    final data = await songListData(db, const SongScope.all(), sort, 'a');
    expect(data.ids, await songIds(db, const SongScope.all(), sort, 'a'));
  });

  test('# of a title sort is one run in front, a-z letters follow', () async {
    final data = await songListData(
      db,
      const SongScope.all(),
      SortOrder.by(SortCriterion.title),
      '',
    );
    final keys = [for (final r in data.sections.runs) r.key];
    expect(keys.first, SectionKey.other);
    expect(keys.toSet(), hasLength(keys.length), reason: 'no key repeats');
  });

  test('rank removed from both queries: runs still follow the rows', () async {
    // The state before the # rank existed: same SQL without the rank term.
    String bare(String sql) => sql.replaceAll(
      RegExp(
        r"\(CASE WHEN substr\((?:MIN\()?t\.\w+\)?,1,1\) BETWEEN 'a' AND 'z' "
        r'THEN 1 ELSE 0 END\)( DESC)?, ',
      ),
      '',
    );
    final raw = await rawColumns();
    for (final desc in [false, true]) {
      final sort = SortOrder.by(SortCriterion.title, descending: desc);
      final idsQ = songIdsQuery(const SongScope.all(), sort, '');
      final secQ = songSectionsQuery(const SongScope.all(), sort, '');
      expect(bare(idsQ.sql), isNot(idsQ.sql));
      expect(bare(secQ.sql), isNot(secQ.sql));
      final idRows = await db
          .customSelect(bare(idsQ.sql), variables: idsQ.vars)
          .get();
      final secRows = await db
          .customSelect(bare(secQ.sql), variables: secQ.vars)
          .get();
      final sections = ListSections.fromBuckets([
        for (final r in secRows)
          (
            key: keyOfBucket(SortCriterion.title, r.data['b']),
            count: r.read<int>('n'),
          ),
      ]);
      expect(expand(sections), [
        for (final r in idRows)
          keyOfRow(SortCriterion.title, raw[r.read<int>('id')]!),
      ], reason: 'desc $desc');
    }
  });

  test(
    'a write queued behind the read cannot split ids from sections',
    () async {
      final sort = SortOrder.by(SortCriterion.title);
      final read = songListData(db, const SongScope.all(), sort, '');
      // Issued while the read runs; the transaction keeps it out.
      final write = addLibraryTrack(
        db,
        source: src,
        locator: 'late.flac',
        title: 'Late',
      );
      final data = await read;
      await write;
      expect(data.sections.total, data.ids.length);
      final after = await songListData(db, const SongScope.all(), sort, '');
      expect(after.ids.length, data.ids.length + 1);
      expect(after.sections.total, after.ids.length);
    },
  );

  test('a criterion that is not a song one is refused', () {
    expect(
      () => songSectionsQuery(
        const SongScope.all(),
        SortOrder.by(SortCriterion.playlistOrder),
        '',
      ),
      throwsArgumentError,
    );
  });

  test('empty list: no ids, no runs', () async {
    final data = await songListData(
      db,
      const SongScope.all(),
      SortOrder.by(SortCriterion.title),
      'qqqq-no-match',
    );
    expect(data.ids, <TrackId>[]);
    expect(data.sections, ListSections.none);
  });

  test('bound filter text is a variable, never SQL', () {
    final q = songSectionsQuery(
      const SongScope.all(),
      SortOrder.by(SortCriterion.title),
      "x' OR 1=1 --",
    );
    expect(q.sql, isNot(contains('OR 1=1')));
    expect(q.vars.whereType<Variable>(), isNotEmpty);
  });
}
