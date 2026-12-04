import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/ui/states/results_skeleton.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'failure_test_support.dart';

void main() {
  testWidgets('loading keeps the heading and shows the skeleton', (
    tester,
  ) async {
    await openResults(tester, const SearchLoading());
    expect(find.text(resultsTitle), findsOneWidget);
    expect(find.byType(ResultsSkeleton), findsOneWidget);
  });

  testWidgets('rows are as tall as real rows; shelf tiles are 140', (
    tester,
  ) async {
    await openResults(tester, const SearchLoading());
    final extent = KMediaCard.extentOf(
      MediaQuery.textScalerOf(tester.element(find.byType(ResultsSkeleton))),
    );
    final list = find.byKey(ResultsSkeleton.rowKey);
    expect(list, findsOneWidget);
    expect(
      tester.widget<KMediaCardSkeletonList>(list).rowCount,
      ResultsSkeleton.rows,
    );
    // Rows are the library's loading KMediaCard, one extent apart.
    final cards = find.descendant(of: list, matching: find.byType(KMediaCard));
    expect(cards, findsNWidgets(ResultsSkeleton.rows));
    expect(
      tester.getTopLeft(cards.at(1)).dy - tester.getTopLeft(cards.at(0)).dy,
      extent,
    );
    final tiles = find.byKey(ResultsSkeleton.tileKey);
    expect(tiles, findsWidgets);
    for (final tile in tiles.evaluate()) {
      expect(
        tester.getSize(find.byElementPredicate((e) => e == tile)).width,
        140,
      );
    }
  });

  for (final (name, width, gutter) in [
    ('mobile', 412.0, 0.0),
    ('desktop', 1400.0, KLayout.gutterDesktop),
  ]) {
    testWidgets('first skeleton card sits at the row gutter on $name', (
      tester,
    ) async {
      await openResults(tester, const SearchLoading(), width: width);
      final card = find.descendant(
        of: find.byKey(ResultsSkeleton.rowKey),
        matching: find.byType(KMediaCard),
      );
      // Measured from the list's own left edge: the desktop shell adds a
      // sidebar before the page.
      final listLeft = tester.getTopLeft(find.byKey(ResultsSkeleton.rowKey)).dx;
      expect(tester.getTopLeft(card.first).dx - listLeft, gutter);
    });
  }

  testWidgets('no spinner; one "Đang tải" for a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await openResults(tester, const SearchLoading());
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.bySemanticsLabel('Đang tải'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the skeleton goes when the answer comes', (tester) async {
    final (_, search) = await openResults(tester, const SearchLoading());
    search.emit(const SearchEmpty());
    await tester.pumpAndSettle();
    expect(find.byType(ResultsSkeleton), findsNothing);
  });
}
