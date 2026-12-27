import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/browse/flat_merge.dart';
import 'package:hilody/src/online/state/browse/tab_state.dart';

import 'browse_test_support.dart';

List<String> _ids(TabLoaded t) => [
  for (final c in (t.content as TabFlat).cards) c.id,
];

void main() {
  test('the first page drops repeated cards and keeps next and rank', () {
    final t = firstFlat(flatPage(['a', 'b', 'a'], next: 'n1', ranked: true));
    expect(_ids(t), ['a', 'b']);
    expect((t.content as TabFlat).ranked, isTrue);
    expect(t.next, 'n1');
    expect(t.rowsLoaded, 2);
    expect(t.seenNext, {'n1'});
  });

  test('an empty list has no next', () {
    final t = firstFlat(const OnlinePage(flat: true, next: 'n1'));
    expect(_ids(t), isEmpty);
    expect(t.next, isNull);
  });

  test('a later page appends only new cards', () {
    final first = firstFlat(flatPage(['a', 'b'], next: 'n1'));
    final t = mergeFlat(first, flatPage(['b', 'c'], next: 'n2'));
    expect(_ids(t), ['a', 'b', 'c']);
    expect(t.next, 'n2');
    expect(t.pagesLoaded, 2);
    expect(t.seenNext, {'n1', 'n2'});
  });

  test('a page that adds nothing stops paging', () {
    final first = firstFlat(flatPage(['a'], next: 'n1'));
    final t = mergeFlat(first, flatPage(['a'], next: 'n2'));
    expect(t.next, isNull);
  });

  test('a next already followed stops paging (a looping plugin)', () {
    final first = firstFlat(flatPage(['a'], next: 'n1'));
    final t = mergeFlat(first, flatPage(['b'], next: 'n1'));
    expect(_ids(t), ['a', 'b']);
    expect(t.next, isNull);
  });

  test('a page without next ends the list', () {
    final first = firstFlat(flatPage(['a'], next: 'n1'));
    expect(mergeFlat(first, flatPage(['b'])).next, isNull);
  });

  test('stops after $maxFlatPages pages', () {
    var t = firstFlat(flatPage(['0'], next: 'n0'));
    for (var i = 1; i < maxFlatPages - 1; i++) {
      t = mergeFlat(t, flatPage(['$i'], next: 'n$i'));
    }
    expect(t.pagesLoaded, maxFlatPages - 1);
    expect(t.next, isNotNull);
    t = mergeFlat(t, flatPage(['last'], next: 'more'));
    expect(t.pagesLoaded, maxFlatPages);
    expect(t.next, isNull);
  });

  test('stops at $maxFlatRows rows', () {
    final first = firstFlat(
      flatPage([for (var i = 0; i < 600; i++) 'a$i'], next: 'n1'),
    );
    expect(first.next, 'n1');
    final t = mergeFlat(
      first,
      flatPage([for (var i = 0; i < 600; i++) 'b$i'], next: 'n2'),
    );
    expect(t.rowsLoaded, 1200);
    expect(t.next, isNull);
  });

  group('a tab of sections', () {
    PageSection section(
      String? title,
      List<String> ids, {
      SectionLayout layout = SectionLayout.list,
    }) => PageSection(
      title: title,
      layout: layout,
      cards: [for (final id in ids) track(id)],
    );
    OnlinePage page(List<PageSection> sections, {String? next}) =>
        OnlinePage(sections: sections, next: next);
    List<(String?, List<String>)> shown(TabLoaded t) => [
      for (final s in (t.content as TabSections).sections)
        (s.title, [for (final c in s.cards) c.id]),
    ];
    TabLoaded first() => firstSections(
      page([
        section('Today', ['a']),
        section('Yesterday', ['b']),
      ], next: 'n1'),
    );

    void expectShown(TabLoaded t, List<(String?, List<String>)> want) =>
        expect('${shown(t)}', '$want');

    test('the first page keeps next', () {
      final t = first();
      expect(t.next, 'n1');
      expect(t.seenNext, {'n1'});
      expect(t.rowsLoaded, 2);
    });

    test('a single page (home) is not paged', () {
      final t = firstSections(
        page([
          section('Today', ['a']),
        ], next: 'n1'),
        ignoreNext: true,
      );
      expect(t.next, isNull);
      expect(t.seenNext, isEmpty);
    });

    for (final title in ['Yesterday', null]) {
      test('a first section titled $title carries on the last one', () {
        final t = mergeSections(
          first(),
          page([
            section(title, ['b', 'c']),
            section('Monday', ['d']),
          ], next: 'n2'),
        );
        expectShown(t, [
          ('Today', ['a']),
          ('Yesterday', ['b', 'c']),
          ('Monday', ['d']),
        ]);
        expect(t.next, 'n2');
        expect(t.rowsLoaded, 4);
        expect(t.pagesLoaded, 2);
      });
    }

    test('another title, or a shelf, starts its own section', () {
      final other = mergeSections(
        first(),
        page([
          section('Monday', ['b']),
        ]),
      );
      expect(shown(other), hasLength(3));
      final shelf = mergeSections(
        first(),
        page([
          section(null, ['c'], layout: SectionLayout.shelf),
        ]),
      );
      expect(shown(shelf), hasLength(3));
    });

    test('a page with no card keeps next and adds nothing', () {
      final t = mergeSections(
        first(),
        const OnlinePage(flat: true, next: 'n2'),
      );
      expect(shown(t), hasLength(2));
      expect(t.next, 'n2');
      expect(t.pagesLoaded, 2);
    });

    test('a page of repeated cards only, or a followed next, ends', () {
      final repeated = mergeSections(
        first(),
        page([
          section(null, ['b']),
        ], next: 'n2'),
      );
      expect(repeated.next, isNull);
      final loop = mergeSections(
        first(),
        page([
          section('Monday', ['c']),
        ], next: 'n1'),
      );
      expect(loop.next, isNull);
    });

    test('stops at $maxFlatRows rows', () {
      final t = mergeSections(
        first(),
        page([
          section('Monday', [for (var i = 0; i < maxFlatRows; i++) 'm$i']),
        ], next: 'n2'),
      );
      expect(t.next, isNull);
    });
  });
}
