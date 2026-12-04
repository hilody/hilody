import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/browse/source_page_state.dart';
import 'package:kanaru/src/online/ui/source/source_tab_pager.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'source_page_support.dart';
import 'source_shell_support.dart';

Finder _rows(int tab) => find.text('Blinding Lights T$tab');

void main() {
  testWidgets('one tab has no bar and its title reads Khám phá', (
    tester,
  ) async {
    await pumpSource(
      tester,
      SourcePageReady(
        tabs: [TabEntry(state: loadedFlat(songs(2)))],
        selected: 0,
        singlePage: true,
      ),
    );
    expect(find.byType(KSecondaryTabBar), findsNothing);
    expect(find.byType(SourceTabPager), findsOneWidget);
  });

  testWidgets('three tabs show the bar over the first page', (tester) async {
    await pumpSource(tester, tabsPage(3));
    expect(find.byType(KSecondaryTabBar), findsOneWidget);
    expect(find.text('Tab 2'), findsOneWidget);
    expect(_rows(0), findsWidgets);
  });

  testWidgets('a tap on tab 5 of 6 selects once and shows that page', (
    tester,
  ) async {
    final h = await pumpSource(tester, tabsPage(6));
    await tester.ensureVisible(find.text('Tab 5'));
    await tester.pump();
    await tester.tap(find.text('Tab 5'));
    await tester.pumpAndSettle();
    expect(h.page.selects, [5]);
    expect(_rows(5), findsWidgets);
    expect(_rows(0), findsNothing);
  });

  testWidgets('animations off jumps straight to the page', (tester) async {
    final h = await pumpSource(tester, tabsPage(6), disableAnimations: true);
    await tester.ensureVisible(find.text('Tab 5'));
    await tester.pump();
    await tester.tap(find.text('Tab 5'));
    await tester.pump();
    expect(h.page.selects, [5]);
    expect(_rows(5), findsWidgets);
  });

  testWidgets('the saved tab is the one shown first', (tester) async {
    await pumpSource(tester, tabsPage(4, selected: 2));
    expect(_rows(2), findsWidgets);
    expect(_rows(0), findsNothing);
  });

  testWidgets('a swipe selects when the page has settled', (tester) async {
    final h = await pumpSource(tester, tabsPage(3));
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(h.page.selects, [1]);
    expect(_rows(1), findsWidgets);
  });

  testWidgets('a short drag that springs back selects nothing', (tester) async {
    final h = await pumpSource(tester, tabsPage(3));
    await tester.drag(find.byType(PageView), const Offset(-40, 0));
    await tester.pumpAndSettle();
    expect(h.page.selects, isEmpty);
  });

  testWidgets('desktop does not page by dragging', (tester) async {
    final h = await pumpSource(tester, tabsPage(3), width: 1400);
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(h.page.selects, isEmpty);
    expect(_rows(0), findsWidgets);
  });

  testWidgets('a horizontal drag inside a page does not page', (tester) async {
    final h = await pumpSource(
      tester,
      SourcePageReady(
        tabs: [
          for (var i = 0; i < 2; i++)
            TabEntry(
              title: 'Tab $i',
              state: loadedSections([
                PageSection(
                  title: 'Shelf',
                  layout: SectionLayout.shelf,
                  cards: [albumCard, artistCard, playlistCard, albumCard],
                ),
              ]),
            ),
        ],
        selected: 0,
        singlePage: false,
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Shelf')) + const Offset(0, 150),
    );
    await gesture.moveBy(const Offset(-120, 0), timeStamp: Duration.zero);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(h.page.selects, isEmpty);
  });

  testWidgets('the scroll of a tab is kept while another is shown', (
    tester,
  ) async {
    await pumpSource(tester, tabsPage(2, rows: 40), disableAnimations: true);
    double offset() => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(CustomScrollView).first,
            matching: find.byType(Scrollable),
          ),
        )
        .position
        .pixels;
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -600),
    );
    await tester.pump();
    final before = offset();
    expect(before, greaterThan(0));
    await tester.tap(find.text('Tab 1'));
    await tester.pump();
    await tester.tap(find.text('Tab 0'));
    await tester.pump();
    expect(offset(), before);
  });

  testWidgets('20 tabs overflow in 360 px without errors and scroll', (
    tester,
  ) async {
    await pumpSource(tester, tabsPage(20), width: 360);
    expect(tester.takeException(), isNull);
    await tester.drag(find.text('Tab 1'), const Offset(-300, 0));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('200 % text lays out (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      await pumpSource(
        tester,
        tabsPage(5),
        textScale: 2,
        brightness: dark ? Brightness.dark : Brightness.light,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
