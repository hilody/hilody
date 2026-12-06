import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/browse/flat_merge.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/browse/paged_runs.dart';
import 'package:kanaru/src/online/state/paged/paged_page_state.dart';
import 'package:kanaru/src/online/state/paged/paged_tab.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';

import '../browse/browse_fixtures.dart' show call, flatPage, track;

PageSection _list(List<String> ids, {String? title, bool ranked = false}) =>
    PageSection(
      title: title,
      layout: SectionLayout.list,
      cards: [for (final id in ids) track(id)],
      ranked: ranked,
    );

PageSection _shelf(List<String> ids) => PageSection(
  title: 'Albums',
  layout: SectionLayout.shelf,
  cards: [for (final id in ids) track(id)],
);

List<String> _ids(TabLoaded t) => [
  for (final c in (t.content as TabFlat).cards) c.id,
];

void main() {
  group('pagedTabFromPage', () {
    test('one titled list is a flat list, `next` kept, title dropped', () {
      final t = pagedTabFromPage(
        OnlinePage(
          sections: [
            _list(['a', 'b'], title: 'Trending'),
          ],
          next: 'p2',
        ),
      );
      expect(t.content, isA<TabFlat>());
      expect(_ids(t), ['a', 'b']);
      expect(t.next, 'p2');
      expect(t.seenNext, {'p2'});
    });

    test('one untitled list is flat, ranked kept', () {
      final t = pagedTabFromPage(
        OnlinePage(
          sections: [
            _list(['a'], ranked: true),
          ],
        ),
      );
      expect((t.content as TabFlat).ranked, isTrue);
      expect(t.next, isNull);
    });

    test('repeats are dropped and the row cap stops paging', () {
      final ids = [for (var i = 0; i < maxFlatRows; i++) 'r$i'];
      final t = pagedTabFromPage(
        OnlinePage(
          sections: [
            _list([...ids, 'r0']),
          ],
          next: 'p2',
        ),
      );
      expect(_ids(t), hasLength(maxFlatRows));
      expect(t.next, isNull);
    });

    test('a plain `items` answer is flat as today', () {
      final t = pagedTabFromPage(flatPage(['a', 'b'], next: 'p2'));
      expect(_ids(t), ['a', 'b']);
      expect(t.next, 'p2');
    });

    test('one list and one shelf keep their sections, not paged', () {
      final t = pagedTabFromPage(
        OnlinePage(
          sections: [
            _list(['a']),
            _shelf(['b']),
          ],
          next: 'p2',
        ),
      );
      final sections = (t.content as TabSections).sections;
      expect(sections, hasLength(2));
      expect(t.next, isNull);
      expect(t.rowsLoaded, 2);
    });

    test('two lists keep their sections', () {
      final t = pagedTabFromPage(
        OnlinePage(
          sections: [
            _list(['a'], title: 'A'),
            _list(['b'], title: 'B'),
          ],
        ),
      );
      expect((t.content as TabSections).sections, hasLength(2));
    });

    test('a lone shelf or a lone top stays a sections answer', () {
      for (final layout in [SectionLayout.shelf, SectionLayout.top]) {
        final t = pagedTabFromPage(
          OnlinePage(
            sections: [
              PageSection(layout: layout, cards: [track('a')]),
            ],
          ),
        );
        expect(t.content, isA<TabSections>(), reason: '$layout');
      }
    });

    test('lazy-only is empty sections', () {
      final t = pagedTabFromPage(
        OnlinePage(
          sections: [
            PageSection(
              layout: SectionLayout.list,
              cards: const [],
              lazy: call('more', 'x'),
            ),
          ],
        ),
      );
      expect((t.content as TabSections).sections, isEmpty);
      expect(pagedTabIsEmpty(t), isTrue);
    });

    test('a list and a lazy section are flat after the drop', () {
      final t = pagedTabFromPage(
        OnlinePage(
          sections: [
            _list(['a']),
            PageSection(
              layout: SectionLayout.list,
              cards: const [],
              lazy: call('more', 'x'),
            ),
            _list(const []),
          ],
          next: 'p2',
        ),
      );
      expect(_ids(t), ['a']);
      expect(t.next, 'p2');
    });
  });

  group('pagedTabIsEmpty', () {
    test('a flat list with no row and no page left is empty', () {
      expect(pagedTabIsEmpty(pagedTabFromPage(flatPage([]))), isTrue);
    });

    test('an empty first page is empty even with a next token', () {
      final t = pagedTabFromPage(flatPage([], next: 'p2'));
      expect(t.next, isNull);
      expect(pagedTabIsEmpty(t), isTrue);
    });

    test('rows or sections with cards are not empty', () {
      expect(pagedTabIsEmpty(pagedTabFromPage(flatPage(['a']))), isFalse);
      expect(
        pagedTabIsEmpty(
          pagedTabFromPage(
            OnlinePage(
              sections: [
                _list(['a']),
                _shelf(['b']),
              ],
            ),
          ),
        ),
        isFalse,
      );
    });
  });

  group('pagedPageApply refresh', () {
    final now = DateTime(2026);
    PagedPageLoaded loaded() => PagedPageLoaded(
      pagedTabFromPage(flatPage(['a'], next: 'p2'))
          .copyWith(refreshing: true, paging: const PagingLoading()),
    );

    PagedPageLoaded apply(OnlineResult<PageRead> r) =>
        pagedPageApply(loaded(), PagedLoad.refresh, r, now) as PagedPageLoaded;

    test('an answer replaces the tab and resets refresh and paging', () {
      final t = apply(OnlineOk(PageRead(flatPage(['b', 'c'], next: 'q2')))).tab;
      expect(_ids(t), ['b', 'c']);
      expect(t.next, 'q2');
      expect(t.refreshing, isFalse);
      expect(t.paging, isA<PagingIdle>());
    });

    test('a failure keeps the rows and records the failure', () {
      final t = apply(
        const OnlineFailed<PageRead>(OnlineFailure(OnlineFailureKind.network)),
      ).tab;
      expect(_ids(t), ['a']);
      expect(t.refreshing, isFalse);
      expect(t.refreshFailure?.kind, OnlineFailureKind.network);
    });

    test('abandoned only ends refreshing', () {
      final t = apply(const OnlineAbandoned<PageRead>()).tab;
      expect(_ids(t), ['a']);
      expect(t.refreshing, isFalse);
      expect(t.refreshFailure, isNull);
    });
  });
}
