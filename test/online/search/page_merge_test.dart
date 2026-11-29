import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/state/search/page_merge.dart';

import 'search_test_support.dart';

List<OnlineCard> cards(String prefix, int from, int n) => [
  for (var i = from; i < from + n; i++) card('$prefix$i'),
];

List<String> ids(PageSection s) => [for (final c in s.cards) c.id];

void main() {
  group('firstResults', () {
    test('Audius shape: top 1 + list 19, the list is the paging section', () {
      final r = firstResults(
        OnlinePage(
          sections: [
            section(SectionLayout.top, cards('t', 0, 1)),
            section(SectionLayout.list, cards('s', 0, 19)),
          ],
          next: 'n1',
        ),
      );
      expect(r.pagingSection, 1);
      expect(r.next, 'n1');
      expect(r.rowsLoaded, 20);
      expect(r.pagesLoaded, 1);
    });

    test('a page without a list ignores next', () {
      final r = firstResults(
        OnlinePage(
          sections: [section(SectionLayout.shelf, cards('a', 0, 3))],
          next: 'n1',
        ),
      );
      expect(r.pagingSection, isNull);
      expect(r.next, isNull);
    });

    test('empty sections are dropped; the last list is the paging one', () {
      final r = firstResults(
        OnlinePage(
          sections: [
            section(SectionLayout.list, cards('a', 0, 2)),
            section(SectionLayout.list, const []),
            section(SectionLayout.list, cards('b', 0, 2)),
          ],
          next: 'n',
        ),
      );
      expect(r.sections.length, 2);
      expect(r.pagingSection, 1);
    });
  });

  group('mergePage', () {
    SearchResults first() => firstResults(
      OnlinePage(
        sections: [
          section(SectionLayout.top, cards('t', 0, 1)),
          section(SectionLayout.list, cards('s', 0, 19)),
        ],
        next: 'n1',
      ),
    );

    test('appends top and list of the next page, skipping repeated ids', () {
      final merged = mergePage(
        first(),
        OnlinePage(
          sections: [
            section(SectionLayout.top, cards('t', 0, 1)), // repeated top
            section(SectionLayout.list, [
              ...cards('s', 18, 1), // repeated id
              ...cards('s', 19, 18),
            ]),
          ],
          next: 'n2',
        ),
      );
      expect(merged.sections.length, 2);
      expect(ids(merged.sections[0]), ['t0']);
      expect(merged.sections[1].cards.length, 19 + 18);
      expect(ids(merged.sections[1]).toSet().length, 37);
      expect(merged.pagesLoaded, 2);
      expect(merged.rowsLoaded, 20 + 18);
      expect(merged.next, 'n2');
      expect(merged.paging, isA<PagingIdle>());
    });

    test('a new top card joins the list', () {
      final merged = mergePage(
        first(),
        OnlinePage(
          sections: [
            section(SectionLayout.top, cards('t', 5, 1)),
            section(SectionLayout.list, cards('s', 19, 2)),
          ],
          next: 'n2',
        ),
      );
      expect(ids(merged.sections[1]).sublist(19), ['t5', 's19', 's20']);
    });

    test('shelves of a later page are dropped', () {
      final merged = mergePage(
        first(),
        OnlinePage(
          sections: [
            section(SectionLayout.shelf, cards('x', 0, 4)),
            section(SectionLayout.list, cards('s', 19, 1)),
          ],
          next: 'n2',
        ),
      );
      expect(merged.sections.length, 2);
      expect(merged.rowsLoaded, 21);
    });

    test('a page with no new row ends paging, whatever its token', () {
      final merged = mergePage(
        first(),
        OnlinePage(
          sections: [section(SectionLayout.list, cards('s', 0, 19))],
          next: 'fresh-token',
        ),
      );
      expect(merged.next, isNull);
      expect(merged.rowsLoaded, 20);
    });

    test('a result without a list never merges later pages', () {
      final noList = firstResults(
        OnlinePage(sections: [section(SectionLayout.shelf, cards('a', 0, 2))]),
      );
      final merged = mergePage(
        noList,
        OnlinePage(
          sections: [section(SectionLayout.list, cards('z', 0, 2))],
          next: 'n',
        ),
      );
      expect(merged.sections.single.cards.length, 2);
      expect(merged.next, isNull);
    });

    test('stops after 50 pages', () {
      var r = first();
      for (var p = 2; p <= 50; p++) {
        expect(r.next, isNotNull, reason: 'page $p is still asked for');
        r = mergePage(
          r,
          OnlinePage(
            sections: [section(SectionLayout.list, cards('p$p-', 0, 1))],
            next: 'n$p',
          ),
        );
      }
      expect(r.pagesLoaded, 50);
      expect(r.next, isNull);
    });

    test('stops at 1000 rows', () {
      var r = firstResults(
        OnlinePage(
          sections: [section(SectionLayout.list, cards('a', 0, 200))],
          next: 'n',
        ),
      );
      for (var p = 0; p < 3; p++) {
        r = mergePage(
          r,
          OnlinePage(
            sections: [section(SectionLayout.list, cards('b$p-', 0, 200))],
            next: 'n$p',
          ),
        );
        expect(r.next, isNotNull);
      }
      r = mergePage(
        r,
        OnlinePage(
          sections: [section(SectionLayout.list, cards('c', 0, 200))],
          next: 'last',
        ),
      );
      expect(r.rowsLoaded, 1000);
      expect(r.next, isNull);
    });
  });
}
