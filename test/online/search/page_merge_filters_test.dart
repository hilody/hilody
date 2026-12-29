import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/search/page_merge.dart';

import 'search_test_support.dart';

List<OnlineCard> cards(String prefix, int n, [OnlineCardKind? kind]) => [
  for (var i = 0; i < n; i++) card('$prefix$i', kind ?? OnlineCardKind.track),
];

List<String> ids(Iterable<OnlineCard> c) => [for (final x in c) x.id];

const _videos = PageFilter(title: 'Songs & Videos', input: 'videos');
const _lists = PageFilter(title: 'Playlists', input: 'playlists');

void main() {
  group('firstResults filters', () {
    test('keeps the filters in order and drops an empty input', () {
      final r = firstResults(
        OnlinePage(
          sections: [section(SectionLayout.list, cards('s', 2))],
          filters: const [
            _videos,
            PageFilter(title: 'Empty', input: ''),
            _lists,
          ],
        ),
      );
      expect([for (final f in r.filters) f.input], ['videos', 'playlists']);
    });

    test('keeps at most maxFilters', () {
      final r = firstResults(
        OnlinePage(
          sections: [section(SectionLayout.list, cards('s', 2))],
          filters: [
            for (var i = 0; i < 30; i++) PageFilter(title: 'f$i', input: 'i$i'),
          ],
        ),
      );
      expect(r.filters.length, 20);
      expect(r.filters.first.input, 'i0');
    });

    test('a list with its own filter still pages: a kind without one '
        'reads on from the general search', () {
      final r = firstResults(
        OnlinePage(
          sections: [
            const PageSection(layout: SectionLayout.list, cards: []),
            PageSection(
              layout: SectionLayout.list,
              cards: cards('s', 8),
              moreFilter: 'videos',
            ),
          ],
          filters: const [_videos],
          next: 'n1',
        ),
      );
      expect(r.pagingSection, 0);
      expect(r.next, 'n1');
    });

    test('a list with another moreFilter still pages', () {
      final r = firstResults(
        OnlinePage(
          sections: [
            PageSection(
              layout: SectionLayout.list,
              cards: cards('s', 8),
              moreFilter: 'other',
            ),
          ],
          filters: const [_videos],
          next: 'n1',
        ),
      );
      expect(r.next, 'n1');
    });

    test('mergePage keeps the filters', () {
      final first = firstResults(
        OnlinePage(
          sections: [section(SectionLayout.list, cards('a', 2))],
          filters: const [_videos],
          next: 'n1',
        ),
      );
      final next = mergePage(
        first,
        OnlinePage(
          sections: [section(SectionLayout.list, cards('b', 2))],
          next: 'n2',
        ),
      );
      expect(next.filters.single.input, 'videos');
    });
  });

  group('one-kind answers', () {
    test('flatten every section, shelves too, without repeats', () {
      final r = firstResults(
        OnlinePage(
          sections: [
            section(SectionLayout.top, [card('a')]),
            section(SectionLayout.list, [card('a'), card('b')]),
            section(SectionLayout.shelf, [card('c')]),
          ],
          next: 'n1',
        ),
        oneKind: true,
      );
      expect(r.oneKind, isTrue);
      expect(r.sections.length, 1);
      expect(r.sections.single.title, isNull);
      expect(ids(r.sections.single.cards), ['a', 'b', 'c']);
      expect(r.pagingSection, 0);
      expect(r.next, 'n1');
      expect(r.rowsLoaded, 3);
    });

    test('an answer of cards without a track is a grid', () {
      final r = firstResults(
        OnlinePage(
          sections: [
            section(
              SectionLayout.shelf,
              cards('p', 3, OnlineCardKind.playlist),
            ),
          ],
          next: 'n1',
        ),
        oneKind: true,
      );
      expect(r.grid, isTrue);
      expect(r.next, 'n1');
    });

    test('rows when a track is among the cards', () {
      final r = firstResults(
        OnlinePage(
          sections: [
            section(SectionLayout.list, [
              card('p0', OnlineCardKind.playlist),
              card('t0'),
            ]),
          ],
        ),
        oneKind: true,
      );
      expect(r.grid, isFalse);
    });

    test('nothing in any section = no sections', () {
      final r = firstResults(const OnlinePage(sections: []), oneKind: true);
      expect(r.sections, isEmpty);
    });

    test('a later page appends every section, shelves too, and keeps grid', () {
      final first = firstResults(
        OnlinePage(
          sections: [
            section(
              SectionLayout.shelf,
              cards('p', 2, OnlineCardKind.playlist),
            ),
          ],
          next: 'n1',
        ),
        oneKind: true,
      );
      final merged = mergePage(
        first,
        OnlinePage(
          sections: [
            section(SectionLayout.list, [
              card('t0'),
              card('p0', OnlineCardKind.playlist),
            ]),
            section(SectionLayout.shelf, [card('t1')]),
          ],
          next: 'n2',
        ),
      );
      expect(ids(merged.sections.single.cards), ['p0', 'p1', 't0', 't1']);
      expect(merged.oneKind, isTrue);
      expect(merged.grid, isTrue, reason: 'fixed by the first page');
      expect(merged.next, 'n2');
    });
  });
}
