import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/search/online_search_controller.dart'
    show onlineSourceSearchProvider;
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/state/see_all/see_all_ref.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru/src/online/ui/see_all/online_see_all_page.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../packages/kanaru_ui/test/support/finders.dart'
    show byIconButton;
import 'online_ui_support.dart';
import 'results_test_support.dart';

import 'results_page_support.dart';

void main() {
  testWidgets('desktop content stays within the readable width', (
    tester,
  ) async {
    await openResults(tester, resultsOf(), width: 1920);
    expect(
      tester.getSize(find.byType(KDetailTitleHost)).width,
      lessThanOrEqualTo(KLayout.readable),
    );
  });

  testWidgets('a desktop search shelf has no arrows, only ›', (tester) async {
    final shelf = SearchResults(
      sections: [
        PageSection(
          title: 'Playlists',
          layout: SectionLayout.shelf,
          cards: [
            for (var i = 0; i < 6; i++)
              OnlineCard(
                kind: OnlineCardKind.playlist,
                id: 'pl$i',
                title: 'Mix $i',
              ),
          ],
        ),
      ],
      rowsLoaded: 0,
    );
    await openResults(tester, shelf, width: 1280);
    expect(byIconButton('Cuộn lùi'), findsNothing);
    expect(byIconButton('Cuộn tới'), findsNothing);
    expect(byIconButton('Xem tất cả'), findsOneWidget);
  });

  testWidgets('a mobile search shelf has no arrows, only ›', (tester) async {
    await openResults(tester, resultsOf());
    expect(byIconButton('Cuộn tới'), findsNothing);
    expect(byIconButton('Xem tất cả'), findsOneWidget);
  });

  testWidgets('a shelf › opens its loaded cards in a Xem tất cả page', (
    tester,
  ) async {
    await openResults(tester, resultsOf());
    await tester.tap(byIconButton('Xem tất cả'));
    await tester.pumpAndSettle();
    expect(find.text('Hết danh sách'), findsOneWidget);
    expect(find.text("Today's Top Hits"), findsOneWidget);
    expect(find.text('After Hours'), findsOneWidget);
    expect(find.text('Dua Lipa'), findsOneWidget);
  });

  testWidgets(
    'a search see-all link with no live search starts none and leaves',
    (tester) async {
      final h = await pumpOnline(
        tester,
        location: OnlineLocations.seeAll(
          sourceId,
          const SearchSeeAll(resultsQuery, 2),
        ),
        overrides: resultsOverrides(FakePlay()),
      );
      await tester.pumpAndSettle();
      expect(
        // ignore: deprecated_member_use -- riverpod 3.5 has no `.exist` yet
        h.container.exists(onlineSourceSearchProvider(searchKey)),
        isFalse,
      );
      expect(find.byType(OnlineSeeAllPage), findsNothing);
    },
  );

  testWidgets('mobile content uses the whole width', (tester) async {
    await openResults(tester, resultsOf());
    expect(tester.getSize(find.byType(KDetailTitleHost)).width, 412);
  });

  for (final width in [412.0, 1280.0]) {
    for (final dark in [false, true]) {
      testWidgets('200 % text, ${dark ? 'dark' : 'light'}, $width wide', (
        tester,
      ) async {
        await openResults(
          tester,
          resultsOf(rows: 8, next: 'p2'),
          width: width,
          textScale: 2,
          brightness: dark ? Brightness.dark : Brightness.light,
        );
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
