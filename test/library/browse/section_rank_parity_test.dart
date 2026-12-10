import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/section_rank_sql.dart';
import 'package:kanaru/src/library/data/browse/song_ids_query.dart';
import 'package:kanaru/src/library/domain/browse/code_point_compare.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/natural_compare.dart';
import 'package:kanaru/src/library/domain/browse/section_keys.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';

import '../../database/support/test_db.dart';
import 'support/library_fixture.dart';

/// Names across code point ranges: every printable ASCII char as a prefix,
/// Latin-1, Latin Extended A/B/Additional, emoji, CJK, kana, Hangul, Cyrillic,
/// leading spaces and symbols.
List<String> _names() {
  final out = <String>[
    for (var c = 0x20; c < 0x7f; c++) '${String.fromCharCode(c)}name',
    for (var c = 0xc0; c < 0x100; c += 3) '${String.fromCharCode(c)}x',
    for (var c = 0x100; c < 0x250; c += 7) '${String.fromCharCode(c)}x',
    for (var c = 0x1e00; c < 0x1f00; c += 11) '${String.fromCharCode(c)}x',
    '😀 smile',
    '\uE000x',
    '\uFF01x',
    '\uFFFDx',
    '\uFF71\uFF72',
    '\uE000😀',
    '😀\uFFFD',
    '🎵',
    '夜に駆ける',
    '日本',
    'あいう',
    'カタカナ',
    '한국어',
    'Привет',
    '  spaced',
    '--dash',
    'Apple',
    'apple',
    'Zebra',
    '1999',
    '(Intro)',
    '{x}',
    '~tilde',
    'Ärger',
    'Đen',
    'Vũ',
  ];
  return out;
}

void main() {
  late AppDatabase db;
  late int src;

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    src = await addSource(db);
  });

  Future<List<int>> ids(SortOrder sort) async => [
    for (final id in await songIds(db, const SongScope.all(), sort, ''))
      id.value,
  ];

  test(
    'title, artist and album order equals compareSortForms in Dart',
    () async {
      final names = _names();
      for (var i = 0; i < names.length; i++) {
        await addLibraryTrack(
          db,
          source: src,
          locator: 't$i.flac',
          title: names[i],
          artists: i % 5 == 0 ? const [] : [names[(i * 7) % names.length]],
          album: i % 4 == 0 ? null : names[(i * 3) % names.length],
        );
      }
      await addLibraryTrack(db, source: src, locator: 'empty.flac', title: '');
      final rows = await db
          .customSelect(
            'SELECT id, title_sort, artist_search, album_search FROM tracks',
          )
          .get();
      final byId = {
        for (final r in rows)
          r.read<int>('id'): (
            title: r.read<String>('title_sort'),
            artist: r.readNullable<String>('artist_search'),
            album: r.readNullable<String>('album_search'),
          ),
      };

      List<int> expected(
        String? Function(int id) key,
        bool desc,
        String? Function(int id) tie,
      ) {
        final all = byId.keys.toList();
        int cmp(int a, int b) {
          final ka = key(a), kb = key(b);
          if (ka == null || kb == null) {
            if (ka == kb) return 0;
            return ka == null ? 1 : -1; // NULL last in both directions
          }
          final c = compareSortForms(ka, kb);
          return desc ? -c : c;
        }

        all.sort((a, b) {
          final c = cmp(a, b);
          if (c != 0) return c;
          // SQL tie-break is plain `title_sort`, no rank.
          final t = compareCodePoints(tie(a)!, tie(b)!);
          return t != 0 ? t : a.compareTo(b);
        });
        return all;
      }

      for (final desc in [false, true]) {
        final order = SortOrder.by(SortCriterion.title, descending: desc);
        expect(
          await ids(order),
          expected((i) => byId[i]!.title, desc, (i) => byId[i]!.title),
          reason: 'title desc=$desc',
        );
        expect(
          await ids(SortOrder.by(SortCriterion.artist, descending: desc)),
          expected((i) => byId[i]!.artist, desc, (i) => byId[i]!.title),
          reason: 'artist desc=$desc',
        );
        expect(
          await ids(SortOrder.by(SortCriterion.album, descending: desc)),
          expected((i) => byId[i]!.album, desc, (i) => byId[i]!.title),
          reason: 'album desc=$desc',
        );
      }
    },
  );

  test('NaturalKey keeps the # group in one block first', () {
    final names = _names();
    final sorted = [...names]..sort(naturalCompare);
    final ranks = [for (final n in sorted) naturalKeyOf(n).rank];
    expect(ranks, [...ranks]..sort());
    expect(ranks.first, 0);
    expect(ranks.last, 1);
    for (final n in names) {
      expect(naturalKeyOf(n).rank, sectionRankOf(naturalKeyOf(n).folded));
    }
  });

  test(
    'sectionRankOf equals sectionRankSql for every BMP unit except surrogates',
    () async {
      final probes = [
        for (var c = 0x01; c <= 0xffff; c++)
          if (c < 0xd800 || c > 0xdfff) String.fromCharCode(c),
        '😀',
        '',
      ];
      final rows = await db
          .customSelect(
            'SELECT value AS s, ${sectionRankSql('value')} AS r '
            'FROM json_each(?)',
            variables: [Variable.withString(jsonEncode(probes))],
          )
          .get();
      expect(rows, hasLength(probes.length));
      for (final r in rows) {
        final s = r.read<String>('s');
        expect(
          r.read<int>('r'),
          sectionRankOf(s),
          reason: 'U+${s.isEmpty ? 0 : s.runes.first.toRadixString(16)}',
        );
      }
    },
  );
}
