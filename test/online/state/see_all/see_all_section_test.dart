import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/browse/source_page_state.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';
import 'package:kanaru/src/online/state/detail/detail_state.dart';
import 'package:kanaru/src/online/state/genre/genre_page_state.dart';
import 'package:kanaru/src/online/state/see_all/see_all_section.dart';

import '../../ui/source/source_page_support.dart';
import '../detail/detail_support.dart' show header;

DetailLoaded _artist(List<PageSection> sections) =>
    DetailLoaded(header: header, rows: const [], sections: sections);

void main() {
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

    test('untitled, shelf, five cards or fewer are null', () {
      final page = readyPage(
        loadedSections([
          PageSection(layout: SectionLayout.list, cards: songs(8)),
          PageSection(
            title: 'Shelf',
            layout: SectionLayout.shelf,
            cards: songs(8),
          ),
          listSection('Five', 5),
        ]),
      );
      for (var i = 0; i < 3; i++) {
        expect(tabSeeAllSection(page, 0, i), isNull, reason: 'section $i');
      }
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

  group('artist', () {
    test('a titled list of six', () {
      final s = listSection('Top', 6);
      final got = artistSeeAllSection(_artist([s]), 0);
      expect(got?.title, 'Top');
      expect(got?.cards, same(s.cards));
    });

    test('five cards, a shelf, a missing index are null', () {
      final state = _artist([
        listSection('Five', 5),
        PageSection(
          title: 'Albums',
          layout: SectionLayout.shelf,
          cards: songs(9),
        ),
      ]);
      expect(artistSeeAllSection(state, 0), isNull);
      expect(artistSeeAllSection(state, 1), isNull);
      expect(artistSeeAllSection(state, 2), isNull);
    });

    test('a state that is not loaded is null', () {
      expect(artistSeeAllSection(const DetailLoading(), 0), isNull);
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
    GenrePageLoaded sections(List<PageSection> list) =>
        GenrePageLoaded(loadedSections(list));

    test('a titled list of six is cut', () {
      final s = listSection('Hot', 6);
      final got = genreSeeAllSection(sections([s]), 0);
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
      expect(genreSeeAllSection(page, 0), isNull);
      expect(genreSeeAllSection(page, 1)?.title, 'Hot');
      expect(genreSeeAllSection(page, 2), isNull);
    });

    test('five cards or fewer, untitled and missing are null', () {
      expect(genreSeeAllSection(sections([listSection('Five', 5)]), 0), isNull);
      expect(
        genreSeeAllSection(
          sections([PageSection(layout: SectionLayout.list, cards: songs(8))]),
          0,
        ),
        isNull,
      );
    });

    test('a flat answer and every state but loaded are null', () {
      expect(
        genreSeeAllSection(GenrePageLoaded(loadedFlat(songs(30))), 0),
        isNull,
      );
      for (final s in <GenrePageState>[
        const GenrePageLoading(),
        const GenrePageNeedsConfig([]),
      ]) {
        expect(genreSeeAllSection(s, 0), isNull);
      }
    });

    test('the same lookup twice is equal (a select does not rebuild)', () {
      final page = sections([listSection('Hot', 6)]);
      expect(genreSeeAllSection(page, 0), genreSeeAllSection(page, 0));
    });
  });
}
