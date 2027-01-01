import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/online/domain/contract/script_call.dart';
import 'package:hilody/src/online/state/paged/more_route.dart';
import 'package:hilody/src/online/ui/see_all/section_opener.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/browse/source_page_controller.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/states/paged_list_skeleton.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart'
    show BuildContext, InkWell, MaterialApp, SizedBox;

import '../../../../packages/hilody_ui/test/support/finders.dart'
    show byIconButton;
import '../../state/browse/browse_fixtures.dart' show failed, flatPage;
import '../genre/genre_support.dart' show genreBrowseKey;
import '../menus/menu_support.dart' show settleMenu;
import '../online_ui_support.dart' show sourceId;
import '../results_test_support.dart' show playlistCard, songs;
import '../source/source_page_fakes.dart' show FakePage;
import '../source/source_page_support.dart'
    show loadedSections, listSection, readyPage;
import 'more_page_support.dart';

const _empty = 'Trang này chưa có nội dung.';

OnlinePage _shelfPage() => OnlinePage(
  sections: [
    PageSection(
      title: 'Videos',
      layout: SectionLayout.shelf,
      cards: songs(3, prefix: 'v'),
    ),
  ],
);

void main() {
  group('first load', () {
    testWidgets(
      'runs the route call; header shows the title and rows skeleton',
      (tester) async {
        final env = await openMore(tester);
        expect(env.client.pages.single.script?.script, 'more');
        expect(env.client.pages.single.script?.input, 'tok');
        expect(find.text('Top Songs'), findsOneWidget);
        expect(find.bySemanticsLabel('Đang tải'), findsOneWidget);
        expect(find.byKey(PagedListSkeleton.rowKey), findsOneWidget);
        expect(find.byKey(PagedListSkeleton.tileKey), findsNothing);
      },
    );

    testWidgets('a grid hint shows six grey tiles', (tester) async {
      await openMore(tester, location: morePageLocation(grid: true));
      expect(find.byKey(PagedListSkeleton.tileKey), findsNWidgets(6));
      expect(find.byKey(PagedListSkeleton.rowKey), findsNothing);
    });

    testWidgets('a grid of artists waits as round tiles', (tester) async {
      await openMore(
        tester,
        location: morePageLocation(grid: true, artists: true),
      );
      final grey = tester
          .widgetList<KShelfSkeletonTile>(find.byType(KShelfSkeletonTile))
          .map((t) => t.kind);
      expect(grey, hasLength(6));
      expect(grey.toSet(), {KShelfSkeletonKind.artist});
    });

    testWidgets('the `›` of an artist shelf asks for a round skeleton', (
      tester,
    ) async {
      final opened = <MoreRoute?>[];
      late BuildContext context;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (c, _) {
              context = c;
              return const SizedBox();
            },
          ),
        ],
        errorBuilder: (_, s) {
          opened.add(moreRouteOf(s.uri.queryParameters));
          return const SizedBox();
        },
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      sectionOpener(context, sourceId, (_) => throw StateError('no see all'))(
        0,
        const PageSection(
          title: 'Artists',
          layout: SectionLayout.shelf,
          cards: [OnlineCard(kind: OnlineCardKind.artist, id: 'a', title: 'A')],
          moreCall: ScriptCall(installId: sourceId, script: 'more', input: 't'),
        ),
      );
      await tester.pumpAndSettle();
      expect((opened.last?.grid, opened.last?.artists), (true, true));
    });

    testWidgets('an empty answer says so and keeps the title', (tester) async {
      final env = await openMore(tester);
      await answerMore(tester, env, flatPage([]));
      expect(find.text(_empty), findsOneWidget);
      expect(find.text('Top Songs'), findsOneWidget);
    });
  });

  group('loaded', () {
    testWidgets('rows with N+ bài, paging on, N bài and the end', (
      tester,
    ) async {
      final env = await openMore(tester);
      await answerMore(tester, env, songsPage(4, next: 'p2'));
      expect(find.text('4+ bài'), findsOneWidget);
      expect(env.client.pages, hasLength(2));
      expect(env.client.pages[1].next, 'p2');
      expect(find.text('Đang tải thêm…'), findsOneWidget);
      await answerMore(tester, env, songsPage(3, prefix: 'More'), call: 1);
      expect(find.byType(OnlineCardRow), findsNWidgets(7));
      expect(find.text('7 bài'), findsOneWidget);
      expect(find.text('Hết danh sách'), findsOneWidget);
    });

    testWidgets('one row reads "1 bài"', (tester) async {
      final env = await openMore(tester);
      await answerMore(tester, env, songsPage(1));
      expect(find.text('1 bài'), findsOneWidget);
    });

    testWidgets('only cards: a grid and no play bar', (tester) async {
      final env = await openMore(
        tester,
        location: morePageLocation(grid: true),
      );
      await answerMore(
        tester,
        env,
        OnlinePage(
          flat: true,
          sections: [
            PageSection(
              layout: SectionLayout.list,
              cards: const [playlistCard],
            ),
          ],
        ),
      );
      expect(find.byType(OnlineCardTile), findsOneWidget);
      expect(find.byType(OnlineCardRow), findsNothing);
      expect(byIconButton('Phát'), findsNothing);
    });

    testWidgets('a failed next page keeps rows and offers Thử lại', (
      tester,
    ) async {
      final env = await openMore(tester);
      await answerMore(tester, env, songsPage(4, next: 'p2'));
      env.client.pages[1].answer(failed(OnlineFailureKind.network));
      await tester.pumpAndSettle();
      expect(find.byType(OnlineCardRow), findsNWidgets(4));
      expect(find.text('Không tải được trang tiếp theo.'), findsOneWidget);
      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      expect(env.client.pages, hasLength(3));
    });

    testWidgets('a row tap plays the loaded rows from that row', (
      tester,
    ) async {
      final env = await openMore(tester);
      await answerMore(tester, env, songsPage(5));
      await tester.tap(find.text('Save Your Tears 1'));
      await tester.pump();
      final call = env.play.calls.single;
      expect(call.tapped, 1);
      expect(call.cards, hasLength(5));
    });

    testWidgets('a page opened from an artist names its queue after the '
        'artist; one with no owner keeps the plugin name', (tester) async {
      final env = await openMore(
        tester,
        location: morePageLocation(
          ownArtist: 'ar1',
          owner: (kind: OnlineCardKind.artist, name: 'The Weeknd'),
        ),
      );
      await answerMore(tester, env, songsPage(5));
      await tester.tap(find.text('Save Your Tears 1'));
      await tester.pump();
      expect(env.play.calls.single.page, (
        kind: OnlineCardKind.artist,
        title: 'The Weeknd',
      ));
    });

    for (final width in [412.0, 1400.0]) {
      testWidgets('a song in a shelf of a page opened from an artist is the '
          'artist\'s at $width', (tester) async {
        final env = await openMore(
          tester,
          width: width,
          location: morePageLocation(
            ownArtist: 'ar1',
            owner: (kind: OnlineCardKind.artist, name: 'The Weeknd'),
          ),
        );
        await answerMore(tester, env, _shelfPage());
        await tester.tap(find.text('Save Your Tears 1'));
        await tester.pump();
        expect(env.play.calls.single.page, (
          kind: OnlineCardKind.artist,
          title: 'The Weeknd',
        ));
      });
    }

    testWidgets('a song in a shelf of a page with no owner plays under the '
        'plugin', (tester) async {
      final env = await openMore(tester);
      await answerMore(tester, env, _shelfPage());
      await tester.tap(find.text('Save Your Tears 1'));
      await tester.pump();
      expect(env.play.calls.single.page, isNull);
    });

    testWidgets('shuffle on a page opened from an artist is the artist\'s', (
      tester,
    ) async {
      final env = await openMore(
        tester,
        location: morePageLocation(
          owner: (kind: OnlineCardKind.artist, name: 'The Weeknd'),
        ),
      );
      await answerMore(tester, env, songsPage(5));
      await tester.tap(byIconButton('Phát ngẫu nhiên'));
      await tester.pump();
      expect(env.play.shuffles, [true]);
      expect(env.play.calls.single.page, (
        kind: OnlineCardKind.artist,
        title: 'The Weeknd',
      ));
    });

    testWidgets('a page with no owner plays under the plugin', (tester) async {
      final env = await openMore(tester);
      await answerMore(tester, env, songsPage(5));
      await tester.tap(find.text('Save Your Tears 1'));
      await tester.pump();
      expect(env.play.calls.single.page, isNull);
    });

    testWidgets('the play queue holds the rows of every loaded page', (
      tester,
    ) async {
      final env = await openMore(tester);
      await answerMore(tester, env, songsPage(4, next: 'p2'));
      await answerMore(tester, env, songsPage(6, prefix: 'More'), call: 1);
      await tester.tap(find.text('Levitating 4'));
      await tester.pump();
      final call = env.play.calls.single;
      expect(call.cards, hasLength(10));
      expect(call.tapped, 8);
    });

    testWidgets('a sections answer has no play bar, no paging, no ›', (
      tester,
    ) async {
      final env = await openMore(tester);
      await answerMore(
        tester,
        env,
        OnlinePage(
          next: 'p2',
          sections: [
            PageSection(
              title: 'A',
              layout: SectionLayout.list,
              cards: songs(8, prefix: 'A'),
            ),
            PageSection(
              title: 'B',
              layout: SectionLayout.list,
              cards: songs(2, prefix: 'B'),
            ),
          ],
        ),
      );
      expect(byIconButton('Phát'), findsNothing);
      expect(byIconButton('Xem tất cả'), findsNothing);
      expect(env.client.pages, hasLength(1));
    });
  });

  group('routes', () {
    for (final script in [
      'music.genre',
      'music.stream',
      'music.search',
      '../x',
    ]) {
      testWidgets('sc=$script leaves and runs nothing', (tester) async {
        final env = await openMore(
          tester,
          location:
              '/online/source/$sourceId/paged?sc=${Uri.encodeQueryComponent(script)}&t=Hot',
        );
        await tester.pumpAndSettle();
        expect(env.h.location, '/online');
        expect(env.client.calls, isEmpty);
      });
    }

    testWidgets('a missing title leaves', (tester) async {
      final env = await openMore(
        tester,
        location: '/online/source/$sourceId/paged?sc=more',
      );
      await tester.pumpAndSettle();
      expect(env.h.location, '/online');
    });
  });

  group('layout', () {
    testWidgets('200 % text on mobile draws without overflow', (tester) async {
      final env = await openMore(tester, textScale: 2);
      await answerMore(tester, env, songsPage(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('desktop rows span the window between the gutters', (
      tester,
    ) async {
      final env = await openMore(tester, width: 1920);
      await answerMore(tester, env, songsPage(2));
      expect(
        tester.getSize(find.byType(OnlineCardRow).first).width,
        greaterThan(KLayout.readable),
      );
    });
  });

  group('owner and menu', () {
    testWidgets('an owner tab refreshed underneath changes nothing here', (
      tester,
    ) async {
      final owner = FakePage(
        readyPage(loadedSections([listSection('Hot', 3)])),
      );
      final env = await openMore(
        tester,
        overrides: [
          sourcePageProvider(genreBrowseKey).overrideWith(() => owner),
        ],
      );
      // The owner page is alive, as it is under a pushed page.
      env.h.container.listen(sourcePageProvider(genreBrowseKey), (_, _) {});
      await answerMore(tester, env, songsPage(3));
      final calls = env.client.calls.length;
      owner.emit(
        loadedSections([listSection('Hot', 5), listSection('New', 2)]),
      );
      await tester.pumpAndSettle();
      expect(env.client.calls, hasLength(calls));
      expect(find.byType(OnlineCardRow), findsNWidgets(3));
      expect(find.text('3 bài'), findsOneWidget);
    });

    testWidgets('the song menu does not link back to the opening artist', (
      tester,
    ) async {
      const weeknd = CardRef(id: 'ar1', name: 'The Weeknd');
      const other = CardRef(id: 'ar2', name: 'Daft Punk');
      final env = await openMore(
        tester,
        location: morePageLocation(ownArtist: 'ar1'),
        capabilities: const OnlineCapabilities(genre: true, artist: true),
      );
      await answerMore(
        tester,
        env,
        OnlinePage(
          flat: true,
          sections: [
            PageSection(
              layout: SectionLayout.list,
              cards: [
                OnlineCard(
                  kind: OnlineCardKind.track,
                  id: 'own',
                  title: 'Starboy',
                  artist: 'The Weeknd',
                  duration: const Duration(minutes: 3),
                  artists: const [weeknd],
                ),
                OnlineCard(
                  kind: OnlineCardKind.track,
                  id: 'foreign',
                  title: 'One More Time',
                  artist: 'Daft Punk',
                  duration: const Duration(minutes: 5),
                  artists: const [other],
                ),
              ],
            ),
          ],
        ),
      );
      await tester.tap(find.byType(KMoreButton).first);
      await settleMenu(tester);
      expect(find.text('Đi tới nghệ sĩ'), findsNothing);
      expect(find.text('Đi tới'), findsNothing);
      await tester.tapAt(const Offset(2, 2));
      await settleMenu(tester);
      await tester.tap(find.byType(KMoreButton).last);
      await settleMenu(tester);
      final row = find.ancestor(
        of: find.text('Đi tới nghệ sĩ'),
        matching: find.byType(InkWell),
      );
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('Daft Punk')),
        findsOneWidget,
      );
    });
  });
}
