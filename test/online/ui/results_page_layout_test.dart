import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../packages/hilody_ui/test/support/finders.dart'
    show byIconButton;
import 'results_test_support.dart';

import 'results_page_support.dart';

void main() {
  testWidgets('desktop content spans the whole window width', (tester) async {
    await openResults(tester, resultsOf(), width: 1920);
    expect(tester.getSize(find.byType(KDetailTitleHost)).width, 1920);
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
    expect(byIconButton('Chỉ playlist'), findsOneWidget);
  });

  testWidgets('a mobile search shelf has no arrows, only ›', (tester) async {
    await openResults(tester, resultsOf());
    expect(byIconButton('Cuộn tới'), findsNothing);
    expect(byIconButton('Chỉ album'), findsOneWidget);
  });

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
