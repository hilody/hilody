import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/source/tab_page.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart' show KMediaCard, buildHilodyTheme;
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/state/browse/browse_queue.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../packages/hilody_ui/test/support/finders.dart'
    show byIconButton;
import '../../state/browse/browse_test_support.dart';
import 'source_page_support.dart';

PageSection _shelf(int n) => PageSection(
  title: 'Playlists',
  layout: SectionLayout.shelf,
  cards: [
    for (var i = 0; i < n; i++)
      OnlineCard(kind: OnlineCardKind.playlist, id: 'pl$i', title: 'Mix $i'),
  ],
);

void main() {
  testWidgets('a list with a more script shows › at 3 rows and opens paged', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(
        loadedSections([
          PageSection(
            title: 'Hot',
            layout: SectionLayout.list,
            cards: songs(3),
            moreCall: call('more', 'tok'),
          ),
        ]),
      ),
      height: 2000,
      withRouter: true,
    );
    await tester.tap(byIconButton('Xem tất cả'));
    await tester.pumpAndSettle();
    expect(
      find.text('paged /online/source/audius/paged?sc=more&in=tok&t=Hot'),
      findsOneWidget,
    );
  });

  testWidgets(
    'a card shelf with a more script opens paged with the grid hint',
    (tester) async {
      await pumpTab(
        tester,
        readyPage(
          loadedSections([
            PageSection(
              title: 'Playlists',
              layout: SectionLayout.shelf,
              cards: _shelf(3).cards,
              moreCall: call('more'),
            ),
          ]),
        ),
        height: 2000,
        withRouter: true,
      );
      await tester.tap(byIconButton('Xem tất cả'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'paged /online/source/audius/paged?sc=more&in&t=Playlists&g=1',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('a cut list opens Xem tất cả of its own tab and index', (
    tester,
  ) async {
    await pumpTab(
      tester,
      twoTabPage(
        loadedSections(const []),
        loadedSections([listSection('Hot', 3), listSection('New', 7)]),
        selected: 1,
      ),
      index: 1,
      height: 2000,
      withRouter: true,
    );
    // Only the section with more than five rows has the arrow.
    expect(byIconButton('Xem tất cả'), findsOneWidget);
    await tester.tap(byIconButton('Xem tất cả'));
    await tester.pumpAndSettle();
    expect(
      find.text('see all /online/source/audius/more?from=tab&tab=1&s=1'),
      findsOneWidget,
    );
  });

  testWidgets('the title opens it too', (tester) async {
    await pumpTab(
      tester,
      readyPage(loadedSections([listSection('Hot', 6)])),
      height: 2000,
      withRouter: true,
    );
    await tester.tap(find.text('Hot'));
    await tester.pumpAndSettle();
    expect(
      find.text('see all /online/source/audius/more?from=tab&tab=0&s=0'),
      findsOneWidget,
    );
  });

  testWidgets('no arrow on five rows; the titled shelf has one', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(loadedSections([listSection('Hot', 5), _shelf(9)])),
      height: 2000,
      withRouter: true,
    );
    expect(byIconButton('Xem tất cả'), findsOneWidget);
    await tester.tap(byIconButton('Xem tất cả'));
    await tester.pumpAndSettle();
    expect(
      find.text('see all /online/source/audius/more?from=tab&tab=0&s=1'),
      findsOneWidget,
    );
  });

  testWidgets('an untitled shelf has no arrow', (tester) async {
    const untitled = PageSection(layout: SectionLayout.shelf, cards: []);
    await pumpTab(
      tester,
      readyPage(
        loadedSections([
          PageSection(layout: untitled.layout, cards: _shelf(5).cards),
        ]),
      ),
      height: 2000,
    );
    expect(byIconButton('Xem tất cả'), findsNothing);
  });

  testWidgets('no arrow on a flat list', (tester) async {
    await pumpTab(tester, readyPage(loadedFlat(songs(9))), height: 2000);
    expect(byIconButton('Xem tất cả'), findsNothing);
  });

  testWidgets('a list section shows its first five rows only', (tester) async {
    await pumpTab(
      tester,
      readyPage(loadedSections([listSection('Hot', 7)])),
      height: 2000,
    );
    expect(find.text('Hot'), findsOneWidget);
    expect(find.byType(OnlineCardRow), findsNWidgets(5));
    expect(find.text('Levitating 4'), findsOneWidget);
    expect(find.text('Blinding Lights 5'), findsNothing);
  });

  testWidgets('an album sharing the id of the playing song is not marked', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(
        loadedSections([
          const PageSection(
            title: 'Songs',
            layout: SectionLayout.list,
            cards: [
              OnlineCard(kind: OnlineCardKind.track, id: '1', title: 'Song'),
            ],
          ),
          const PageSection(
            title: 'Albums',
            layout: SectionLayout.list,
            cards: [
              OnlineCard(kind: OnlineCardKind.album, id: '1', title: 'Album'),
            ],
          ),
        ]),
      ),
      height: 2000,
      overrides: [
        isCurrentTrackProvider(const TrackId(7)).overrideWithValue(true),
      ],
    );
    ProviderScope.containerOf(tester.element(find.byType(TabPage)))
        .read(playedIdsProvider(BrowseListKey(pageKey, 0)).notifier)
        .record({'1': const TrackId(7)});
    await tester.pump();
    final cards = tester.widgetList<KMediaCard>(find.byType(KMediaCard));
    expect(cards.map((c) => c.current), [true, false]);
  });

  testWidgets('a section with no cards is dropped', (tester) async {
    await pumpTab(
      tester,
      readyPage(
        loadedSections([
          const PageSection(
            title: 'Nothing here',
            layout: SectionLayout.list,
            cards: [],
          ),
          listSection('Hot', 2),
        ]),
      ),
    );
    expect(find.text('Nothing here'), findsNothing);
    expect(find.text('Hot'), findsOneWidget);
  });

  testWidgets('a tab with nothing to show says so', (tester) async {
    await pumpTab(tester, readyPage(loadedSections(const [])));
    expect(find.text('Tab này chưa có nội dung.'), findsOneWidget);
  });

  testWidgets('a ranked section numbers its rows', (tester) async {
    await pumpTab(
      tester,
      readyPage(loadedSections([listSection('Chart', 3, ranked: true)])),
    );
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    final cards = tester.widgetList<KMediaCard>(find.byType(KMediaCard));
    expect(cards.map((c) => c.positionMax), everyElement(3));
    expect(cards.map((c) => c.ranked), everyElement(isTrue));
  });

  testWidgets('an unranked section shows no numbers', (tester) async {
    await pumpTab(tester, readyPage(loadedSections([listSection('Hot', 3)])));
    for (final n in ['1', '2', '3']) {
      expect(find.text(n), findsNothing);
    }
  });

  testWidgets('a desktop shelf has no ‹ › buttons, only the ›', (tester) async {
    await pumpTab(tester, readyPage(loadedSections([_shelf(6)])), width: 1280);
    expect(byIconButton('Cuộn lùi'), findsNothing);
    expect(byIconButton('Cuộn tới'), findsNothing);
    expect(byIconButton('Xem tất cả'), findsOneWidget);
  });

  testWidgets('a mobile shelf has no ‹ › buttons', (tester) async {
    await pumpTab(tester, readyPage(loadedSections([_shelf(6)])));
    expect(byIconButton('Cuộn tới'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets('long title at 200 % text, ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      await pumpTab(
        tester,
        readyPage(
          loadedSections([
            listSection(
              'Danh sách nhạc thịnh hành nhất tuần này trên Audius',
              3,
            ),
          ]),
        ),
        textScale: 2,
        brightness: dark ? Brightness.dark : Brightness.light,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(OnlineCardRow), findsWidgets);
    });
  }

  Future<BrowseRig> pumpPaged(
    WidgetTester tester,
    Size size,
    OnlinePage first,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rig = BrowseRig(
      overrides: [
        nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
        // The rig has a plugin row and no database to read its manifest from.
        onlineCapabilitiesProvider(browseKey.installId)
            .overrideWithValue(const OnlineCapabilities()),
      ],
    )..open();
    await tester.pump();
    rig.client.homes.single.answer(homeTabs(['History']));
    await tester.pump();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: rig.container,
        child: MaterialApp(
          locale: const Locale('vi'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildHilodyTheme(brightness: Brightness.light),
          home: const Scaffold(
            body: TabPage(pageKey: browseKey, index: 0, sourceName: 'Audius'),
          ),
        ),
      ),
    );
    rig.client.pages.single.answer(pageOk(first));
    await tester.pumpAndSettle();
    return rig;
  }

  PageSection day(String title, int n) => PageSection(
    title: title,
    layout: SectionLayout.list,
    cards: [for (var i = 0; i < n; i++) track('$title$i')],
  );

  Future<void> answer(WidgetTester tester, BrowseRig rig, OnlinePage page) {
    rig.client.pages.last.answer(pageOk(page));
    return tester.pumpAndSettle();
  }

  testWidgets('a first page shorter than the window asks for the next by '
      'itself', (tester) async {
    final rig = await pumpPaged(
      tester,
      const Size(1200, 1000),
      OnlinePage(sections: [day('today', 5)], next: 'older'),
    );
    expect(rig.client.pages, hasLength(2));
    expect(rig.client.pages.last.next, 'older');
  });

  testWidgets('a page merged into a full section at the bottom asks again by '
      'itself', (tester) async {
    final rig = await pumpPaged(
      tester,
      const Size(412, 800),
      OnlinePage(
        sections: [for (var d = 0; d < 4; d++) day('d$d', 5)],
        next: 'p2',
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(rig.client.pages, hasLength(2));
    await answer(tester, rig, OnlinePage(sections: [day('d3', 9)], next: 'p3'));
    expect(rig.client.pages, hasLength(3));
    expect(rig.client.pages.last.next, 'p3');
  });

  testWidgets('empty pages stop after three; the button asks again and '
      'counts from zero', (tester) async {
    final rig = await pumpPaged(
      tester,
      const Size(1200, 1000),
      OnlinePage(sections: [day('today', 5)], next: 'p2'),
    );
    for (var i = 3; i <= 5; i++) {
      await answer(tester, rig, OnlinePage(sections: const [], next: 'p$i'));
    }
    expect(rig.client.pages, hasLength(4));
    expect(find.text('Đang tải thêm…'), findsNothing);
    await tester.tap(find.text('Tải tiếp'));
    await tester.pumpAndSettle();
    expect(rig.client.pages, hasLength(5));
    expect(rig.client.pages.last.next, 'p5');
    expect(find.text('Đang tải thêm…'), findsOneWidget);
    await answer(tester, rig, const OnlinePage(sections: [], next: 'p6'));
    expect(rig.client.pages, hasLength(6));
  });

  testWidgets('the end of a paged sections tab asks the script for next, and '
      'the new section joins the play queue', (tester) async {
    tester.view.physicalSize = const Size(412, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rig = BrowseRig(
      overrides: [
        nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
        // The rig has a plugin row and no database to read its manifest from.
        onlineCapabilitiesProvider(browseKey.installId)
            .overrideWithValue(const OnlineCapabilities()),
      ],
    )..open();
    await tester.pump();
    rig.client.homes.single.answer(homeTabs(['History']));
    await tester.pump();
    PageSection day(String title, int n) => PageSection(
      title: title,
      layout: SectionLayout.list,
      cards: [for (var i = 0; i < n; i++) track('$title$i')],
    );
    rig.client.pages.single.answer(
      pageOk(
        OnlinePage(
          sections: [for (var d = 0; d < 4; d++) day('d$d', 5)],
          next: 'older',
        ),
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: rig.container,
        child: MaterialApp(
          locale: const Locale('vi'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildHilodyTheme(brightness: Brightness.light),
          home: const Scaffold(
            body: TabPage(pageKey: browseKey, index: 0, sourceName: 'Audius'),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(rig.client.pages, hasLength(1));

    final scroll = find.byType(CustomScrollView);
    await tester.drag(scroll, const Offset(0, -3000));
    await tester.pump();
    expect(rig.client.pages.last.next, 'older');
    expect(rig.client.pages, hasLength(2));
    await tester.drag(scroll, const Offset(0, -3000));
    await tester.pump();
    expect(find.text('Đang tải thêm…'), findsOneWidget);

    rig.client.pages.last.answer(
      pageOk(OnlinePage(sections: [day('older', 2)])),
    );
    await tester.pump();
    await tester.drag(scroll, const Offset(0, -3000));
    await tester.pump();
    expect(find.text('Hết danh sách'), findsOneWidget);
    expect(
      browseQueueCards(rig.loaded(0)).map((c) => c.id),
      containsAll(['older0', 'older1']),
    );
  });
}
