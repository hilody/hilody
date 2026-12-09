import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/genre_list.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/ui/rows/online_card_row.dart';
import 'package:kanaru/src/online/ui/rows/online_card_tile.dart';
import 'package:kanaru/src/online/ui/rows/online_top_result_card.dart';
import 'package:kanaru/src/online/ui/states/paged_list_skeleton.dart';
import 'package:kanaru/src/online/ui/states/shelf_skeleton_row.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../state/browse/browse_fixtures.dart' show failed, flatPage, pageOk;
import 'full_width_support.dart';
import 'genre/genre_support.dart';
import 'results_page_support.dart';
import 'results_test_support.dart';
import 'see_all/more_page_support.dart';

OnlinePage _playlists(int n) => OnlinePage(
  flat: true,
  sections: [
    PageSection(
      layout: SectionLayout.list,
      cards: [
        for (var i = 0; i < n; i++)
          OnlineCard(
            kind: OnlineCardKind.playlist,
            id: 'pl$i',
            title: 'Mix $i',
          ),
      ],
    ),
  ],
);

void main() {
  group('more page, rows', () {
    for (final w in desktopWidths) {
      testWidgets('${w.toInt()}: header, rows and skeleton share the gutter', (
        tester,
      ) async {
        final env = await openMore(tester, width: w);
        final skel = coverLeft(
          tester,
          find.byKey(PagedListSkeleton.rowKey),
          56,
        );
        expect(skel, greaterThan(gutter));
        await answerMore(tester, env, flatPage(['a', 'b', 'c']));
        final row = unionOf(tester, find.byType(OnlineCardRow));
        expect(row.left, gutter);
        expect(row.right, w - gutter);
        expect(coverLeft(tester, find.byType(OnlineCardRow).first, 56), skel);
        expect(tester.getRect(find.byType(PageHeader)).left, gutter);
        expect(tester.takeException(), isNull);
      });

      testWidgets('${w.toInt()}: the error text stays centred', (tester) async {
        final env = await openMore(tester, width: w);
        env.client.pages[0].answer(failed(OnlineFailureKind.server));
        await tester.pumpAndSettle();
        expectCentred(tester, find.textContaining('Thử lại'), w);
      });

      testWidgets('${w.toInt()}: the empty text stays centred', (tester) async {
        final env = await openMore(tester, width: w);
        env.client.pages[0].answer(pageOk(const OnlinePage(sections: [])));
        await tester.pumpAndSettle();
        expectCentred(tester, find.text('Trang này chưa có nội dung.'), w);
      });
    }
  });

  group('more page, grid', () {
    final columns = <double, int>{1200: 6, 1440: 7, 1920: 10};
    for (final w in desktopWidths) {
      testWidgets('${w.toInt()}: grid and skeleton agree', (tester) async {
        final env = await openMore(
          tester,
          width: w,
          location: morePageLocation(grid: true),
        );
        final skelCols = firstRowCount(
          tester,
          find.byKey(PagedListSkeleton.tileKey),
        );
        final skelLeft = tester
            .getTopLeft(find.byKey(PagedListSkeleton.tileKey).first)
            .dx;
        await answerMore(tester, env, _playlists(40));
        final tiles = find.byType(OnlineCardTile);
        expect(tester.getTopLeft(tiles.first).dx, gutter);
        expect(tester.getRect(tiles.first).left, skelLeft);
        final cols = firstRowCount(tester, tiles);
        // The skeleton draws six tiles: a wider window shows fewer than a row.
        expect(skelCols, math.min(6, cols));
        expect(unionOf(tester, tiles).right, lessThanOrEqualTo(w - gutter));
        expect(cols, columns[w]);
      });
    }
  });

  group('genre list', () {
    final columns = <double, int>{1200: 5, 1440: 6, 1920: 8};
    for (final w in desktopWidths) {
      testWidgets('${w.toInt()}: tiles from the gutter, skeleton agrees', (
        tester,
      ) async {
        final env = await pumpGenre(tester, location: genresLocation, width: w);
        final skelCols = firstRowCount(tester, find.byType(KColorTile));
        expect(tester.getTopLeft(find.byType(KColorTile).first).dx, gutter);
        env.client.genreLists.single.answer(
          genresOk([
            GenreGroup(
              title: 'Mood',
              genres: [for (var i = 0; i < 30; i++) genreOf('G$i')],
            ),
          ]),
        );
        await tester.pumpAndSettle();
        final tiles = find.byType(KColorTile);
        expect(tester.getTopLeft(tiles.first).dx, gutter);
        expect(skelCols, math.min(6, firstRowCount(tester, tiles)));
        expect(unionOf(tester, tiles).right, lessThanOrEqualTo(w - gutter));
        expect(firstRowCount(tester, tiles), columns[w]);
      });
    }
  });

  group('genre page', () {
    for (final w in desktopWidths) {
      testWidgets('${w.toInt()}: rows from gutter to gutter', (tester) async {
        final env = await pumpGenre(
          tester,
          location: genreLocation('lofi'),
          extra: genreOf('Lofi'),
          width: w,
        );
        expect(find.byKey(ShelfSkeletonRow.tileKey), findsWidgets);
        env.client.pages[0].answer(pageOk(flatPage(['a', 'b'])));
        await tester.pumpAndSettle();
        final row = unionOf(tester, find.byType(OnlineCardRow));
        expect(row.left, gutter);
        expect(row.right, w - gutter);
      });
    }
  });

  group('search results', () {
    for (final w in desktopWidths) {
      testWidgets('${w.toInt()}: top card and rows span the gutters', (
        tester,
      ) async {
        await openResults(tester, resultsOf(), width: w);
        final top = tester.getRect(find.byType(OnlineTopResultCard));
        expect(top.left, gutter);
        expect(top.right, w - gutter);
        final row = unionOf(tester, find.byType(OnlineCardRow));
        expect(row.left, gutter);
        expect(row.right, w - gutter);
        expect(tester.getSize(find.byType(OnlineCardTile).first).width, 150);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
