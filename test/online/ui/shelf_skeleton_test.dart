import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/state/link/link_open_state.dart';
import 'package:kanaru/src/online/ui/rows/online_card_tile.dart';
import 'package:kanaru/src/online/ui/states/shelf_skeleton_row.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show KSkeletonLine;

import 'failure_test_support.dart';
import 'genre/genre_support.dart';
import 'link_page_support.dart';
import 'source/source_page_support.dart';

/// Left (relative to its own row), width and height of the grey and of the
/// loaded shelf cards; the row's own height; top of [below] when given.
typedef _Shelf = ({List<Rect> cards, double rowHeight, double? belowTop});

_Shelf _measure(WidgetTester tester, Finder cards, {String? below}) {
  final row = find
      .ancestor(of: cards.first, matching: find.byType(ListView))
      .first;
  final rowRect = tester.getRect(row);
  return (
    cards: [
      for (var i = 0; i < 2; i++)
        tester.getRect(cards.at(i)).shift(Offset(-rowRect.left, -rowRect.top)),
    ],
    rowHeight: rowRect.height,
    belowTop: below == null ? null : tester.getTopLeft(find.text(below)).dy,
  );
}

/// Takes the page down so the next one starts from nothing.
Future<void> _clear(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

Finder get _grey => find.byKey(ShelfSkeletonRow.tileKey);

List<OnlineCard> _playlists(int n) => [
  for (var i = 0; i < n; i++)
    OnlineCard(kind: OnlineCardKind.playlist, id: 'pl$i', title: 'Mix $i'),
];

PageSection _loadedShelf() => PageSection(
  title: 'Playlists',
  layout: SectionLayout.shelf,
  cards: _playlists(6),
);

void _same(_Shelf grey, _Shelf loaded) {
  for (var i = 0; i < 2; i++) {
    expect(grey.cards[i].left, loaded.cards[i].left, reason: 'left of card $i');
    expect(grey.cards[i].width, loaded.cards[i].width, reason: 'width $i');
  }
  expect(grey.rowHeight, closeTo(loaded.rowHeight, 0.01));
}

void main() {
  for (final width in [412.0, 1440.0]) {
    for (final scale in [1.0, 2.0]) {
      final at = '$width wide, text x$scale';

      testWidgets('source page tab: grey shelf cards match the loaded ones, '
          '$at', (tester) async {
        await pumpTab(
          tester,
          readyPage(const TabLoading()),
          width: width,
          textScale: scale,
        );
        expect(_grey, findsAtLeastNWidgets(2));
        final grey = _measure(tester, _grey);
        await _clear(tester);
        await pumpTab(
          tester,
          readyPage(loadedSections([_loadedShelf()])),
          width: width,
          textScale: scale,
        );
        _same(grey, _measure(tester, find.byType(OnlineCardTile)));
      });

      testWidgets('lazy section: grey shelf matches the loaded one and the '
          'content below stays put, $at', (tester) async {
        PageSection lazy() =>
            lazySection('Playlists', layout: SectionLayout.shelf);
        final below = listSection('Below', 3);
        await pumpTab(
          tester,
          readyPage(
            loadedSections([lazy(), below], lazy: {0: const LazyLoading()}),
          ),
          width: width,
          textScale: scale,
        );
        expect(_grey, findsAtLeastNWidgets(2));
        expect(
          find.descendant(
            of: _grey.first,
            matching: find.byType(KSkeletonLine),
          ),
          findsNWidgets(2),
        );
        final grey = _measure(tester, _grey, below: 'Below');
        await _clear(tester);
        await pumpTab(
          tester,
          readyPage(
            loadedSections(
              [lazy(), below],
              lazy: {0: LazyLoaded(_playlists(6))},
            ),
          ),
          width: width,
          textScale: scale,
        );
        final loaded = _measure(
          tester,
          find.byType(OnlineCardTile),
          below: 'Below',
        );
        _same(grey, loaded);
        expect(grey.belowTop, closeTo(loaded.belowTop!, 0.01));
      });

      Future<_Shelf> reference(WidgetTester tester) async {
        await pumpTab(
          tester,
          readyPage(loadedSections([_loadedShelf()])),
          width: width,
          textScale: scale,
        );
        final loaded = _measure(tester, find.byType(OnlineCardTile));
        await _clear(tester);
        return loaded;
      }

      testWidgets('search results: grey shelf matches a loaded one, $at', (
        tester,
      ) async {
        final loaded = await reference(tester);
        await openResults(
          tester,
          const SearchLoading(),
          width: width,
          textScale: scale,
        );
        _same(_measure(tester, _grey), loaded);
      });

      testWidgets('one genre: grey shelf matches a loaded one, $at', (
        tester,
      ) async {
        final loaded = await reference(tester);
        await pumpGenre(
          tester,
          location: genreLocation('lofi'),
          extra: genreOf('Lofi'),
          width: width,
          textScale: scale,
        );
        _same(_measure(tester, _grey), loaded);
      });

      testWidgets('opened link: grey shelf matches a loaded one, $at', (
        tester,
      ) async {
        final loaded = await reference(tester);
        await openLink(
          tester,
          const LinkChecking(),
          width: width,
          textScale: scale,
        );
        _same(_measure(tester, _grey), loaded);
      });
    }
  }
}
