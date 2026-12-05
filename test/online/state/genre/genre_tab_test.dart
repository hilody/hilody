import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/browse/flat_merge.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';
import 'package:kanaru/src/online/state/genre/genre_tab.dart';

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
  group('genreTabFromPage', () {
    test('one titled list is a flat list, `next` kept, title dropped', () {
      final t = genreTabFromPage(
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
      final t = genreTabFromPage(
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
      final t = genreTabFromPage(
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
      final t = genreTabFromPage(flatPage(['a', 'b'], next: 'p2'));
      expect(_ids(t), ['a', 'b']);
      expect(t.next, 'p2');
    });

    test('one list and one shelf keep their sections, not paged', () {
      final t = genreTabFromPage(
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
      final t = genreTabFromPage(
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
        final t = genreTabFromPage(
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
      final t = genreTabFromPage(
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
      expect(genreTabIsEmpty(t), isTrue);
    });

    test('a list and a lazy section are flat after the drop', () {
      final t = genreTabFromPage(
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

  group('genreTabIsEmpty', () {
    test('a flat list with no row and no page left is empty', () {
      expect(genreTabIsEmpty(genreTabFromPage(flatPage([]))), isTrue);
    });

    test('an empty first page is empty even with a next token', () {
      final t = genreTabFromPage(flatPage([], next: 'p2'));
      expect(t.next, isNull);
      expect(genreTabIsEmpty(t), isTrue);
    });

    test('rows or sections with cards are not empty', () {
      expect(genreTabIsEmpty(genreTabFromPage(flatPage(['a']))), isFalse);
      expect(
        genreTabIsEmpty(
          genreTabFromPage(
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
}
