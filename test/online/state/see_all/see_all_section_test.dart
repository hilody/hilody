import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/domain/contract/script_call.dart';
import 'package:kanaru/src/online/state/browse/source_page_state.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';
import 'package:kanaru/src/online/state/detail/detail_state.dart';
import 'package:kanaru/src/online/state/paged/paged_page_state.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/state/see_all/see_all_section.dart';

import '../../ui/source/source_page_support.dart';
import '../detail/detail_support.dart' show header;

DetailLoaded _artist(List<PageSection> sections) =>
    DetailLoaded(header: header, rows: const [], sections: sections);

SearchResults _results(List<PageSection> sections, {bool oneKind = false}) =>
    SearchResults(sections: sections, rowsLoaded: 0, oneKind: oneKind);

void main() {
  group('search', () {
    final shelf = PageSection(
      title: 'Playlists',
      layout: SectionLayout.shelf,
      cards: songs(3),
    );

    test('a titled shelf is found', () {
      final got = searchSeeAllSection(
        _results([listSection('L', 9), shelf]),
        1,
      );
      expect(got?.title, 'Playlists');
      expect(got?.cards, same(shelf.cards));
    });

    test('a list without a cut, top, untitled shelf are null', () {
      final s = _results([
        listSection('L', 9),
        PageSection(title: 'Top', layout: SectionLayout.top, cards: songs(1)),
        PageSection(layout: SectionLayout.shelf, cards: songs(3)),
      ]);
      for (var i = 0; i < 3; i++) {
        expect(searchSeeAllSection(s, i), isNull, reason: 'section $i');
      }
    });

    test('out of range, one-kind and non-result states are null', () {
      expect(searchSeeAllSection(_results([shelf]), 1), isNull);
      expect(searchSeeAllSection(_results([shelf], oneKind: true), 0), isNull);
      expect(searchSeeAllSection(const SearchLoading(), 0), isNull);
    });
  });

  group('tab', () {
    test('a plain list of six', () {
      final s = listSection('Hot', 6);
      final got = tabSeeAllSection(readyPage(loadedSections([s])), 0, 0);
      expect(got?.title, 'Hot');
      expect(got?.cards, same(s.cards));
    });

    test('the same lookup twice is equal (a select does not rebuild)', () {
      final page = readyPage(loadedSections([listSection('Hot', 6)]));
      expect(tabSeeAllSection(page, 0, 0), tabSeeAllSection(page, 0, 0));
    });

    test('a lazy section takes the cards it loaded', () {
      final cards = songs(7);
      final page = readyPage(
        loadedSections([lazySection('Lazy')], lazy: {0: LazyLoaded(cards)}),
      );
      final got = tabSeeAllSection(page, 0, 0);
      expect(got?.cards, same(cards));
      expect(tabSeeAllSection(page, 0, 0), got);
    });

    test('a lazy section not loaded yet is null', () {
      for (final lazy in <Map<int, LazyState>>[
        const {},
        const {0: LazyLoading()},
      ]) {
        final page = readyPage(
          loadedSections([lazySection('Lazy')], lazy: lazy),
        );
        expect(tabSeeAllSection(page, 0, 0), isNull);
      }
    });

    test('untitled, top and five cards or fewer are null', () {
      final page = readyPage(
        loadedSections([
          PageSection(layout: SectionLayout.list, cards: songs(8)),
          PageSection(layout: SectionLayout.shelf, cards: songs(8)),
          PageSection(title: 'Top', layout: SectionLayout.top, cards: songs(8)),
          listSection('Five', 5),
        ]),
      );
      for (var i = 0; i < 4; i++) {
        expect(tabSeeAllSection(page, 0, i), isNull, reason: 'section $i');
      }
    });

    test('a titled shelf of any size has one', () {
      final s = PageSection(
        title: 'Shelf',
        layout: SectionLayout.shelf,
        cards: songs(2),
      );
      final got = tabSeeAllSection(readyPage(loadedSections([s])), 0, 0);
      expect(got?.cards, same(s.cards));
    });

    test('a list with a more script has one even at five rows', () {
      final s = PageSection(
        title: 'More',
        layout: SectionLayout.list,
        cards: songs(3),
        moreCall: const ScriptCall(
          installId: 'x',
          script: 'tab.js',
          input: 'x',
        ),
      );
      expect(
        tabSeeAllSection(readyPage(loadedSections([s])), 0, 0)?.cards,
        same(s.cards),
      );
    });

    test('a missing tab or section, a flat tab, a wrong state are null', () {
      final page = readyPage(loadedSections([listSection('Hot', 6)]));
      expect(tabSeeAllSection(page, 1, 0), isNull);
      expect(tabSeeAllSection(page, 0, 1), isNull);
      expect(tabSeeAllSection(readyPage(loadedFlat(songs(9))), 0, 0), isNull);
      expect(tabSeeAllSection(readyPage(const TabLoading()), 0, 0), isNull);
      expect(tabSeeAllSection(const SourcePageLoading(), 0, 0), isNull);
    });

    test('the ranked flag passes through', () {
      final page = readyPage(
        loadedSections([listSection('Chart', 6, ranked: true)]),
      );
      expect(tabSeeAllSection(page, 0, 0)?.ranked, isTrue);
    });
  });

  group('detail', () {
    test('an artist page cuts its lists: a titled list of six', () {
      final s = listSection('Top', 6);
      final got = detailSeeAllSection(_artist([s]), 0, cutLists: true);
      expect(got?.title, 'Top');
      expect(got?.cards, same(s.cards));
    });

    test('an artist page: five cards and a missing index are null', () {
      final state = _artist([listSection('Five', 5)]);
      expect(detailSeeAllSection(state, 0, cutLists: true), isNull);
      expect(detailSeeAllSection(state, 1, cutLists: true), isNull);
    });

    test('a shelf has one on any detail page', () {
      final state = _artist([
        PageSection(
          title: 'Albums',
          layout: SectionLayout.shelf,
          cards: songs(9),
        ),
      ]);
      expect(detailSeeAllSection(state, 0, cutLists: true), isNotNull);
      expect(detailSeeAllSection(state, 0, cutLists: false), isNotNull);
    });

    test('album and playlist pages cut no list', () {
      final state = _artist([listSection('Long', 9)]);
      expect(detailSeeAllSection(state, 0, cutLists: false), isNull);
    });

    test('a state that is not loaded is null', () {
      expect(
        detailSeeAllSection(const DetailLoading(), 0, cutLists: true),
        isNull,
      );
    });
  });

  group('sectionHasSeeAll', () {
    bool has(
      SectionLayout layout, {
      String? title = 'T',
      int cards = 3,
      int? max,
      bool more = false,
    }) => sectionHasSeeAll(
      layout: layout,
      title: title,
      cards: cards,
      maxListRows: max,
      more: more,
    );

    test('untitled never, top never', () {
      expect(has(SectionLayout.shelf, title: null), isFalse);
      expect(has(SectionLayout.top, more: true), isFalse);
    });

    test('shelf always; list by cut or more', () {
      expect(has(SectionLayout.shelf), isTrue);
      expect(has(SectionLayout.list), isFalse);
      expect(has(SectionLayout.list, cards: 6, max: 5), isTrue);
      expect(has(SectionLayout.list, cards: 5, max: 5), isFalse);
      expect(has(SectionLayout.list, more: true), isTrue);
    });
  });

  test('cards of other kinds count', () {
    final cards = [
      for (var i = 0; i < 6; i++)
        OnlineCard(kind: OnlineCardKind.album, id: 'a$i', title: 'A $i'),
    ];
    final page = readyPage(
      loadedSections([
        PageSection(title: 'Albums', layout: SectionLayout.list, cards: cards),
      ]),
    );
    expect(tabSeeAllSection(page, 0, 0)?.cards, same(cards));
  });

  group('genre', () {
    PagedPageLoaded sections(List<PageSection> list) =>
        PagedPageLoaded(loadedSections(list));

    test('a titled list of six is cut', () {
      final s = listSection('Hot', 6);
      final got = pagedSeeAllSection(sections([s]), 0);
      expect(got?.title, 'Hot');
      expect(got?.cards, same(s.cards));
    });

    test('the index is the position in the sections of the page', () {
      final page = sections([
        PageSection(
          title: 'Shelf',
          layout: SectionLayout.shelf,
          cards: songs(8),
        ),
        listSection('Hot', 7),
      ]);
      expect(pagedSeeAllSection(page, 0)?.title, 'Shelf');
      expect(pagedSeeAllSection(page, 1)?.title, 'Hot');
      expect(pagedSeeAllSection(page, 2), isNull);
    });

    test('five cards or fewer, untitled and missing are null', () {
      expect(pagedSeeAllSection(sections([listSection('Five', 5)]), 0), isNull);
      expect(
        pagedSeeAllSection(
          sections([PageSection(layout: SectionLayout.list, cards: songs(8))]),
          0,
        ),
        isNull,
      );
    });

    test('a flat answer and every state but loaded are null', () {
      expect(
        pagedSeeAllSection(PagedPageLoaded(loadedFlat(songs(30))), 0),
        isNull,
      );
      for (final s in <PagedPageState>[
        const PagedPageLoading(),
        const PagedPageNeedsConfig([]),
      ]) {
        expect(pagedSeeAllSection(s, 0), isNull);
      }
    });

    test('the same lookup twice is equal (a select does not rebuild)', () {
      final page = sections([listSection('Hot', 6)]);
      expect(pagedSeeAllSection(page, 0), pagedSeeAllSection(page, 0));
    });
  });
}
