import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/browse/source_page_state.dart';
import 'package:hilody/src/online/state/match/info_note_setting.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/ui/source/source_tab_pager.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/memory_settings_store.dart';
import '../online_ui_support.dart' show iconButton;
import 'source_page_support.dart';
import 'source_shell_support.dart';

Finder _rows(int tab) => find.text('Blinding Lights T$tab');

const _genre = OnlineCapabilities(genre: true);

void main() {
  group('Thể loại icon', () {
    final icon = iconButton(KIcons.genres);

    testWidgets('genre.js puts it before the first tab, inside the bar', (
      tester,
    ) async {
      await pumpSource(tester, tabsPage(3), capabilities: _genre);
      expect(
        find.descendant(of: find.byType(KSecondaryTabBar), matching: icon),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(icon).dx,
        lessThan(tester.getTopLeft(find.text('Tab 0')).dx),
      );
    });

    testWidgets('without genre.js the bar has no icon', (tester) async {
      await pumpSource(tester, tabsPage(3));
      expect(icon, findsNothing);
    });

    testWidgets(
      'one tab has no bar, so the page has no icon (the header does)',
      (tester) async {
        await pumpSource(
          tester,
          SourcePageReady(
            tabs: [TabEntry(state: loadedFlat(songs(2)))],
            selected: 0,
            singlePage: true,
          ),
          capabilities: _genre,
        );
        expect(icon, findsNothing);
      },
    );

    testWidgets('the icon stays while the tabs scroll', (tester) async {
      await pumpSource(tester, tabsPage(20), capabilities: _genre);
      final before = tester.getTopLeft(icon);
      await tester.ensureVisible(find.text('Tab 19'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(icon), before);
    });
  });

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
    await tester.pump(); // selects the tab, jumps after the frame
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

  testWidgets('the bar underline follows the finger before the page settles', (
    tester,
  ) async {
    final h = await pumpSource(tester, tabsPage(3));
    double bar() => tester
        .widget<KSecondaryTabBar>(find.byType(KSecondaryTabBar))
        .position!
        .value;
    expect(bar(), 0);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PageView)),
    );
    // The first move only crosses the touch slop.
    await gesture.moveBy(const Offset(-50, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-100, 0));
    await tester.pump();
    final first = bar();
    expect(first, greaterThan(0));
    expect(first, lessThan(1));
    await gesture.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(bar(), greaterThan(first));
    // Nothing is selected until the page comes to rest.
    expect(h.page.selects, isEmpty);
    await gesture.moveBy(const Offset(-100, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(h.page.selects, [1]);
    expect(bar(), closeTo(1, 0.001));
  });

  testWidgets('a bar tap moves the underline with the page', (tester) async {
    await pumpSource(tester, tabsPage(3));
    double bar() => tester
        .widget<KSecondaryTabBar>(find.byType(KSecondaryTabBar))
        .position!
        .value;
    await tester.tap(find.text('Tab 2'));
    await tester.pump(); // selects the tab
    await tester.pump(); // starts the page animation
    await tester.pump(const Duration(milliseconds: 60));
    expect(bar(), inExclusiveRange(0, 2));
    await tester.pumpAndSettle();
    expect(bar(), closeTo(2, 0.001));
  });

  testWidgets('a tap back while the page has barely moved goes back', (
    tester,
  ) async {
    final h = await pumpSource(tester, tabsPage(3));
    double bar() => tester
        .widget<KSecondaryTabBar>(find.byType(KSecondaryTabBar))
        .position!
        .value;
    await tester.tap(find.text('Tab 2'));
    await tester.pump(); // selects the tab
    await tester.pump(); // starts the page animation
    await tester.pump(const Duration(milliseconds: 30));
    expect(bar(), inExclusiveRange(0, 0.5));
    await tester.tap(find.text('Tab 0'));
    await tester.pumpAndSettle();
    expect(h.page.selects, [2, 0]);
    expect(bar(), closeTo(0, 0.001));
    expect(_rows(0), findsWidgets);
    expect(_rows(2), findsNothing);
  });

  testWidgets('a tap on the tab passing by stops there', (tester) async {
    await pumpSource(tester, tabsPage(3));
    double bar() => tester
        .widget<KSecondaryTabBar>(find.byType(KSecondaryTabBar))
        .position!
        .value;
    await tester.tap(find.text('Tab 2'));
    await tester.pump(); // selects the tab
    await tester.pump(); // starts the page animation
    await tester.pump(const Duration(milliseconds: 60));
    expect(bar(), inExclusiveRange(0.5, 1.5));
    await tester.tap(find.text('Tab 1'));
    await tester.pumpAndSettle();
    expect(bar(), closeTo(1, 0.001));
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
    // Each tap selects in one frame and jumps after it.
    await tester.tap(find.text('Tab 1'));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Tab 0'));
    await tester.pump();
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

  testWidgets('the view-only note closes for good, for that source only', (
    tester,
  ) async {
    final settings = MemorySettingsStore();
    // Closed on another source: this one's still shows.
    await settings.write('online.infoNoteClosed', ['another']);
    await pumpSource(
      tester,
      tabsPage(1),
      capabilities: const OnlineCapabilities(plays: false),
      overrides: [
        settingsStoreProvider.overrideWithValue(settings),
        matchedTracksProvider('audius')
            .overrideWith((ref) => Stream.value(const {})),
      ],
    );
    final note = find.textContaining('Audius chỉ để xem.');
    expect(note, findsOneWidget);
    await tester.tap(iconButton(KIcons.close));
    await tester.pumpAndSettle();
    expect(note, findsNothing);
    expect(settings.read('online.infoNoteClosed'), [
      'another',
      startsWith('audius@'),
    ]);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SourceTabPager)),
    );
    container.read(onlineInfoNoteClosedProvider.notifier).keepOnly({'another'});
    await tester.pumpAndSettle();
    expect(settings.read('online.infoNoteClosed'), ['another']);
    expect(note, findsOneWidget);
  });
}
