import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/browse/browse_key.dart';
import 'package:hilody/src/online/state/browse/source_page_controller.dart';
import 'package:hilody/src/online/state/browse/tab_state.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/state/see_all/see_all_ref.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/online/ui/see_all/online_see_all_page.dart';
import 'package:material_ui/material_ui.dart'
    show Brightness, Navigator, PageRouteBuilder, Text, showDialog;

import '../../../../packages/hilody_ui/test/support/finders.dart'
    show byIconButton;
import '../../state/browse/browse_fixtures.dart'
    show flatPage, pageOk, sectionPage;
import '../genre/genre_support.dart' show GenreEnv, genreLocation, pumpGenre;
import '../online_ui_support.dart';
import '../source/source_page_support.dart';

const _empty = 'Trang này chưa có nội dung.';
final _see = OnlineLocations.seeAll(sourceId, const TabSeeAll(0, 0));

/// The page key the see-all page builds from the fake install row.
final BrowseKey _key = (
  installId: sourceId,
  installedAt: audius().installedAt,
  packageSha256: audius().packageSha256,
);

PageSection _albums(int n) => PageSection(
  title: 'Albums for you',
  layout: SectionLayout.list,
  cards: [
    for (var i = 0; i < n; i++)
      OnlineCard(kind: OnlineCardKind.album, id: 'al$i', title: 'Album $i'),
  ],
);

class _Open {
  _Open(this.h, this.page, this.play);

  final OnlineHarness h;
  final FakePage page;
  final BrowsePlay play;
}

Future<_Open> _open(
  WidgetTester tester, {
  List<PageSection>? sections,
  double textScale = 1,
  double width = 412,
  Brightness brightness = Brightness.light,
  Map<String, TrackId> upserted = const {},
  bool shell = false,
  List<Override> overrides = const [],
}) async {
  final page = FakePage(
    readyPage(loadedSections(sections ?? [listSection('Hot', 7)])),
  );
  final play = BrowsePlay()..upserted = upserted;
  final h = await pumpOnline(
    tester,
    location: '/online',
    shell: shell,
    textScale: textScale,
    width: width,
    brightness: brightness,
    extraRoutes: [
      GoRoute(path: '/album', builder: (_, _) => const Text('album page')),
      GoRoute(path: '/other', builder: (_, _) => const Text('other page')),
    ],
    overrides: [
      sourcePageProvider(_key).overrideWith(() => page),
      onlinePlayActionProvider.overrideWithValue(play),
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      ...overrides,
    ],
  );
  // Over another page, so a leave is told from a second one by where it ends.
  // (A shell branch holds only its own routes, so there it is the root.)
  if (!shell) {
    unawaited(h.router.push('/album'));
    await tester.pumpAndSettle();
  }
  unawaited(h.router.push(_see));
  await tester.pumpAndSettle();
  return _Open(h, page, play);
}

void main() {
  testWidgets('the header names the section; the bar counts every row', (
    tester,
  ) async {
    await _open(tester, sections: [listSection('Hot', 7)]);
    expect(find.text('Hot'), findsOneWidget);
    expect(find.text('7 bài'), findsOneWidget);
    expect(find.byType(OnlineCardRow), findsNWidgets(7));
    expect(find.text('Hết danh sách'), findsOneWidget);
  });

  testWidgets('the last section of a tab with a next page has no end line', (
    tester,
  ) async {
    final o = await _open(tester, sections: [listSection('Hot', 7)]);
    o.page.emit(
      TabLoaded(
        content: TabSections([listSection('Hot', 7)]),
        rowsLoaded: 7,
        next: 'older',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OnlineCardRow), findsNWidgets(7));
    expect(find.text('Hết danh sách'), findsNothing);
  });

  testWidgets('a section of cards only is a grid, no play bar', (tester) async {
    await _open(tester, sections: [_albums(6)]);
    expect(find.byType(OnlineCardTile), findsWidgets);
    expect(find.byType(OnlineCardRow), findsNothing);
    expect(byIconButton('Phát'), findsNothing);
    expect(find.text('Hết danh sách'), findsOneWidget);
  });

  testWidgets('a shelf of tracks opens as rows with the play bar', (
    tester,
  ) async {
    await _open(
      tester,
      sections: [
        PageSection(
          title: 'Fresh',
          layout: SectionLayout.shelf,
          cards: songs(4),
        ),
      ],
    );
    expect(find.text('Fresh'), findsOneWidget);
    expect(find.text('4 bài'), findsOneWidget);
    expect(find.byType(OnlineCardRow), findsNWidgets(4));
    expect(find.text('Hết danh sách'), findsOneWidget);
  });

  testWidgets('a shelf of playlists opens as a grid', (tester) async {
    await _open(
      tester,
      sections: [
        PageSection(
          title: 'Mixes',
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
    );
    expect(find.byType(OnlineCardTile), findsWidgets);
    expect(find.byType(OnlineCardRow), findsNothing);
    expect(byIconButton('Phát'), findsNothing);
    expect(find.text('Hết danh sách'), findsOneWidget);
  });

  testWidgets('a row tap plays the whole section from that row', (
    tester,
  ) async {
    final o = await _open(tester, sections: [listSection('Hot', 7)]);
    await tester.tap(find.text('Save Your Tears 6'));
    await tester.pump();
    final call = o.play.calls.single;
    // A Xem tất cả of a source page plays under the plugin only.
    expect(call.page, isNull);
    expect(call.tapped, 6);
    expect(call.cards.map((c) => c.id), [for (var i = 0; i < 7; i++) 'Hot$i']);
    expect(o.play.shuffles, [false]);
  });

  testWidgets('shuffle plays the section from the picked row with the flag', (
    tester,
  ) async {
    final o = await _open(tester, sections: [listSection('Hot', 7)]);
    await tester.tap(byIconButton('Phát ngẫu nhiên'));
    await tester.pump();
    expect(o.play.shuffles, [true]);
    expect(o.play.calls.single.tapped, inInclusiveRange(0, 6));
    expect(o.play.calls.single.cards, hasLength(7));
  });

  testWidgets('the row played from this page shows the playing look', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(
      tester,
      sections: [listSection('Hot', 7)],
      overrides: [
        isCurrentTrackProvider(const TrackId(7)).overrideWithValue(true),
      ],
    );
    expect(find.semantics.byValue('Đang phát'), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(OnlineCardRow).first),
    );
    container
        .read(
          playedIdsProvider(SeeAllListKey(const TabSeeAll(0, 0), _key))
              .notifier,
        )
        .record({'Hot1': const TrackId(7)});
    await tester.pump();
    expect(find.semantics.byValue('Đang phát'), findsOneWidget);
    semantics.dispose();
  });

  group('the section goes away', () {
    testWidgets('on top the page leaves once, to the page below', (
      tester,
    ) async {
      final o = await _open(tester);
      expect(o.h.location, '/online/source/$sourceId/more');
      o.page.emit(loadedSections([listSection('Hot', 3)]));
      await tester.pumpAndSettle();
      expect(o.h.location, '/album');
      expect(find.text('album page'), findsOneWidget);
    });

    testWidgets('another title at the same index counts as gone', (
      tester,
    ) async {
      final o = await _open(tester);
      o.page.emit(loadedSections([listSection('New', 7)]));
      await tester.pumpAndSettle();
      expect(o.h.location, '/album');
    });

    testWidgets('under a pushed page nothing is popped; leaves once on top', (
      tester,
    ) async {
      final o = await _open(tester);
      unawaited(o.h.router.push('/other'));
      await tester.pumpAndSettle();
      o.page.emit(loadedSections([listSection('Hot', 3)]));
      await tester.pumpAndSettle();
      expect(o.h.location, '/other');
      expect(find.text('other page'), findsOneWidget);
      o.h.router.pop();
      await tester.pumpAndSettle();
      expect(o.h.location, '/album');
      expect(find.text('other page'), findsNothing);
    });

    testWidgets('under a dialog the page leaves behind it, dialog untouched', (
      tester,
    ) async {
      final o = await _open(tester);
      final context = tester.element(find.byType(OnlineSeeAllPage));
      unawaited(
        showDialog<void>(
          context: context,
          builder: (_) => const Text('a dialog'),
        ),
      );
      await tester.pumpAndSettle();
      o.page.emit(loadedSections([listSection('Hot', 3)]));
      await tester.pumpAndSettle();
      expect(find.text('a dialog'), findsOneWidget);
      Navigator.of(context, rootNavigator: true).pop();
      await tester.pumpAndSettle();
      expect(o.h.location, '/album');
    });

    testWidgets('under a root dialog of a shell the dialog stays open', (
      tester,
    ) async {
      final o = await _open(tester, shell: true);
      final context = tester.element(find.byType(OnlineSeeAllPage));
      final root = Navigator.of(context, rootNavigator: true);
      unawaited(
        showDialog<void>(
          context: context,
          builder: (_) => const Text('a dialog'),
        ),
      );
      await tester.pumpAndSettle();
      o.page.emit(loadedSections([listSection('Hot', 3)]));
      await tester.pumpAndSettle();
      // The page left through its own navigator; the dialog was not popped.
      expect(o.h.location, '/online');
      expect(find.text('a dialog'), findsOneWidget);
      expect(find.text(_empty), findsNothing);
      root.pop();
      await tester.pumpAndSettle();
      expect(find.text('a dialog'), findsNothing);
      expect(o.h.location, '/online');
    });

    testWidgets('a page opened over a gone section in the same frame stays', (
      tester,
    ) async {
      final o = await _open(tester);
      final navigator = Navigator.of(
        tester.element(find.byType(OnlineSeeAllPage)),
      );
      o.page.emit(loadedSections([listSection('Hot', 3)]));
      // Registered before the frame, so it runs ahead of the page's own
      // after-frame leave.
      tester.binding.addPostFrameCallback((_) {
        unawaited(
          navigator.push(
            PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => const Text('newer page'),
            ),
          ),
        );
      });
      await tester.pumpAndSettle();
      expect(find.text('newer page'), findsOneWidget);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(o.h.location, '/album');
    });

    testWidgets('a section gone during a back swipe shows its empty page, not '
        'a blank one', (tester) async {
      final o = await _open(tester);
      final navigator = Navigator.of(
        tester.element(find.byType(OnlineSeeAllPage)),
      );
      navigator.didStartUserGesture();
      o.page.emit(loadedSections([listSection('Hot', 3)]));
      await tester.pump();
      await tester.pump();
      expect(find.text(_empty), findsOneWidget);
      expect(o.h.location, '/online/source/$sourceId/more');
      navigator.didStopUserGesture();
      await tester.pumpAndSettle();
      expect(o.h.location, '/album');
    });

    testWidgets('a section that never was leaves at once', (tester) async {
      final o = await _open(tester, sections: [listSection('Hot', 3)]);
      expect(o.h.location, '/album');
    });
  });

  testWidgets('an install that is gone goes to the root', (tester) async {
    final h = await pumpOnline(
      tester,
      location: _see,
      plugin: const AsyncData(null),
    );
    expect(h.location, '/online');
  });

  testWidgets('a link the route cannot read leaves after the frame', (
    tester,
  ) async {
    final h = await pumpOnline(
      tester,
      location: '/online/source/$sourceId/more?from=tab&tab=99&s=0',
    );
    expect(h.location, '/online');
  });

  for (final dark in [false, true]) {
    testWidgets('long title at 200 % text, ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      await _open(
        tester,
        sections: [
          listSection('Danh sách nhạc thịnh hành nhất tuần này trên Audius', 7),
        ],
        textScale: 2,
        brightness: dark ? Brightness.dark : Brightness.light,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(OnlineCardRow), findsWidgets);
    });
  }

  testWidgets('desktop keeps the readable width', (tester) async {
    await _open(tester, width: 1400);
    expect(tester.takeException(), isNull);
    expect(find.byType(OnlineCardRow), findsWidgets);
  });

  group('a genre section', () {
    final see = OnlineLocations.seeAll(sourceId, const GenreSeeAll('lofi', 1));

    /// The genre page answered with [page], then the Xem tất cả page on top.
    Future<GenreEnv> open(WidgetTester tester, OnlinePage page) async {
      final env = await pumpGenre(tester, location: genreLocation('lofi'));
      env.client.pages.single.answer(pageOk(page));
      await tester.pumpAndSettle();
      unawaited(env.h.router.push(see));
      await tester.pumpAndSettle();
      return env;
    }

    testWidgets('lists every row of the cut section of the genre page', (
      tester,
    ) async {
      final env = await open(
        tester,
        sectionPage([
          PageSection(
            title: 'Shelf',
            layout: SectionLayout.shelf,
            cards: songs(3, prefix: 'sh'),
          ),
          listSection('Hot', 7),
        ]),
      );
      expect(env.h.location, '/online/source/$sourceId/more');
      expect(env.client.pages, hasLength(1));
      expect(find.text('Hot'), findsOneWidget);
      expect(find.text('7 bài'), findsOneWidget);
      expect(find.byType(OnlineCardRow), findsNWidgets(7));
      await tester.tap(find.text('Save Your Tears 1'));
      await tester.pump();
      expect(env.play.calls.single.cards, hasLength(7));
    });

    testWidgets('a flat answer has no cut section: the page leaves', (
      tester,
    ) async {
      final env = await open(tester, flatPage(['a', 'b']));
      expect(env.h.location, '/online/source/$sourceId/genre');
    });
  });
}
