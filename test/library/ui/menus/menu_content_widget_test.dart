import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/ui/covers/cover_dialog_head.dart';
import 'package:hilody/src/library/ui/menus/album_menu.dart';
import 'package:hilody/src/library/ui/menus/menu_action_runner.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/library/ui/menus/menu_layout.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/menu_page_presenter.dart';
import 'package:hilody/src/library/ui/menus/menu_renderer.dart';
import 'package:hilody/src/library/ui/menus/open_menu.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/library/ui/menus/song_menu_header.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/media/domain/track_art.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/playback/ui/track_block.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/fake_playback_commands.dart';
import '../support/detail_fixture.dart';
import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'menu_fakes.dart';
import 'menu_fixtures.dart';
import 'menu_pump.dart';

void main() {
  testWidgets('empty album keeps three disabled tiles and a disabled heart', (
    t,
  ) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final spec = buildAlbumMenu(
      AlbumMenuData(
        album: albumSummary('Blue', 'Miles'),
        key: albumKeyOf('Blue', 'Miles'),
        ids: const [],
        folders: const [],
      ),
      const MenuOrigin.own(),
      env(),
    );
    final page = renderMenu(
      spec,
      l10n,
      MenuActionRunner(c, t.element(find.byType(Scaffold))),
    );
    expect(
      page.actions.map((a) => a.disabledReason),
      List.filled(3, l10n.libraryNothingToPlay),
    );
    expect(page.headerAction!.disabledReason, l10n.libraryNothingToPlay);
  });
  testWidgets(
    'row tiles override bar slots and preserve live titles and disabled reasons',
    (t) async {
      await t.pumpWidget(const MaterialApp(home: Scaffold()));
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final runner = MenuActionRunner(c, t.element(find.byType(Scaffold)));
      final title = ValueNotifier('Sleep in 5');
      final short = ValueNotifier('5');
      final running = ValueNotifier(true);
      addTearDown(title.dispose);
      addTearDown(short.dispose);
      addTearDown(running.dispose);
      final spec = MenuSpec(
        header: const MenuHeader(image: MenuImage.tile, title: 'Song'),
        groups: [
          [
            MenuItemSpec(
              MenuItemId.sleepTimer,
              icon: KIcons.play,
              title: 'Sleep timer',
              liveTitle: title,
              liveTileLabel: short,
              tileActive: running,
              action: MenuAction.run((_) async {}),
            ),
            const MenuItemSpec(
              MenuItemId.lyrics,
              icon: KIcons.play,
              title: 'Lyrics source',
              enabled: false,
              subtitle: 'Missing',
            ),
            const MenuItemSpec(
              MenuItemId.playlist,
              icon: KIcons.play,
              title: 'Save song',
              enabled: false,
            ),
          ],
        ],
        actionBar: const MenuActionBarSpec(kind: MenuBarKind.song),
      );
      expect(renderMenu(spec, l10n, runner).legacyBar, isTrue);
      final page = renderMenu(
        placeMenu(spec, MenuKind.nowPlaying),
        l10n,
        runner,
      );
      expect(page.actions.map((a) => a.label), ['Playlist', 'Sleep', 'Lyrics']);
      expect(page.actions.first.tooltip, 'Save song');
      expect(page.actions.first.disabledReason, l10n.libraryRowCannotPlay);
      expect(page.actions.last.disabledReason, 'Missing');
      expect(page.actions[1].name, 'Sleep in 5');
      expect(page.actions[1].liveLabel, same(short));
      expect(page.actions[1].active, same(running));
      title.value = 'Sleep in 4';
      expect(page.actions[1].name, 'Sleep in 4');
      expect(page.headerAction, isNotNull);
      expect(page.groups, isEmpty);
      expect(
        renderMenu(
          placeMenu(
            spec.copyWith(groups: [], clearActionBar: true),
            MenuKind.short,
          ),
          l10n,
          runner,
        ).actions,
        isEmpty,
      );
    },
  );

  group('Copy sub-page clipboard & snackbar', () {
    testWidgets(
      'tapping an item in Copy sub-page copies exact value, closes menu once, and shows "Copied"',
      (tester) async {
        final copied = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied.add((call.arguments as Map)['text'] as String);
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        final container = ProviderContainer();
        addTearDown(container.dispose);
        late BuildContext root;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (c) {
                    root = c;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );

        final spec = buildSongMenu(
          SongMenuData(
            info: trackInfo(),
            links: trackLinks(),
            favorite: false,
            selected: false,
          ),
          const MenuOrigin.list(),
          env(),
        );
        final runner = MenuActionRunner(container, root);
        final page = renderMenu(spec, l10n, runner);
        final menu = showKLayeredMenu(root, root: page);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Copy'));
        await tester.pumpAndSettle();
        expect(find.text('Miles – So What'), findsOneWidget);
        expect(find.text('/home/u/Music/Blue/1.flac'), findsOneWidget);

        await tester.tap(find.text('Miles – So What'));
        await tester.pumpAndSettle();
        await menu;

        expect(copied, ['Miles – So What']);
        expect(find.text('Copied'), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
      },
    );
  });

  group('Action bar live toggle & disabled slots', () {
    testWidgets(
      'disabled bar action stays in place with reason tooltip and tapping it keeps menu open',
      (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        late BuildContext root;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (c) {
                    root = c;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );

        final spec = MenuSpec(
          header: const MenuHeader(image: MenuImage.track, title: 'Song'),
          groups: const [],
          actionBar: MenuActionBarSpec(
            kind: MenuBarKind.song,
            queueIds: trackIds(1),
            favoriteIds: trackIds(1),
            selectDisabledReason: 'Selection unavailable here',
          ),
        );
        final runner = MenuActionRunner(container, root);
        final page = renderMenu(spec, l10n, runner);
        unawaited(showKLayeredMenu(root, root: page));
        await tester.pumpAndSettle();

        // All 5 slots rendered including disabled Select.
        expect(find.text('Next'), findsOneWidget);
        expect(find.text('Queue'), findsOneWidget);
        expect(find.text('Favorite'), findsOneWidget);
        expect(find.text('Playlist'), findsOneWidget);
        expect(find.text('Select'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Tooltip &&
                w.message == 'Select, Selection unavailable here',
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Select, Selection unavailable here'),
          findsOneWidget,
        );

        // Tapping disabled slot does not close the menu.
        await tester.tap(find.text('Select'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
      },
    );

    testWidgets(
      'live ♥ closes when closesOnTap is true (un-favoriting online song) and stays open when false',
      (tester) async {
        final fav = ValueNotifier<bool>(false);
        addTearDown(fav.dispose);
        final calls = <bool>[];
        final container = ProviderContainer();
        addTearDown(container.dispose);
        late BuildContext root;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (c) {
                    root = c;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );

        final spec = MenuSpec(
          header: const MenuHeader(
            image: MenuImage.track,
            title: 'Online Song',
          ),
          groups: const [],
          actionBar: MenuActionBarSpec(
            kind: MenuBarKind.song,
            favoriteLive: fav,
            favoriteToggle: (currentOn) => MenuAction.run((_) async {
              calls.add(!currentOn);
              if (!currentOn) fav.value = true;
            }),
          ),
          favoriteClosesWhenOn: true,
        );
        final runner = MenuActionRunner(container, root);
        final page = renderMenu(spec, l10n, runner);
        final menu = showKLayeredMenu(root, root: page);
        await tester.pumpAndSettle();

        // Tap when OFF -> stays open and flips to Favorited.
        await tester.tap(find.text('Favorite'));
        await tester.pumpAndSettle();
        expect(calls, [true]);
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.text('Favorited'), findsOneWidget);

        // Tap when ON -> closes menu and runs removal.
        await tester.tap(find.text('Favorited'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        await menu;
        expect(calls, [true, false]);
      },
    );

    testWidgets(
      'collection adds in place and closes before offering undo on removal',
      (tester) async {
        final h = await pumpLibrary(
          tester,
          initial: '/library/albums',
          width: 400,
          height: 844,
          playback: FakePlaybackCommands(),
        );
        await addAlbum(h, 'Blue', 'Miles', year: 1959, tracks: 2);
        await h.settle(tester);

        final key = albumKeyOf('Blue', 'Miles');
        final context = tester.element(find.text('Blue').first);
        unawaited(openAlbumMenu(context, key));
        await pumpMenu(tester);

        // Real KMenuActionBar driven by presentMenu + favoriteTrackIdsProvider.
        expect(find.byType(KMenuActionBar), findsOneWidget);
        expect(bySheetIconButton('Add all to favorites'), findsOneWidget);
        expect(bySheetIconButton('Remove all from favorites'), findsNothing);

        // Tap Favorite all -> stays open, flips live to Favorited, all tracks favorited.
        await tester.tap(bySheetIconButton('Add all to favorites'));
        await settleIo(tester);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(bySheetIconButton('Remove all from favorites'), findsOneWidget);
        final favsAfterAdd = h.container.read(favoriteTrackIdsProvider).value!;
        expect(favsAfterAdd, hasLength(2));

        // Clear the "Added 2 to Favorites" SnackBar so the action bar below it
        // can be tapped directly.
        ScaffoldMessenger.of(context).removeCurrentSnackBar();
        await tester.pump();

        // Keep watching after the menu releases its own subscription.
        final favorites = h.container.listen(
          favoriteTrackIdsProvider,
          (_, _) {},
        );
        addTearDown(favorites.close);
        // Removal closes the menu so Undo remains reachable.
        await tester.tap(bySheetIconButton('Remove all from favorites'));
        await settleIo(tester);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(bySheetIconButton('Add all to favorites'), findsNothing);
        expect(find.text('Undo').hitTestable(), findsOneWidget);
        await pumpUntil(
          tester,
          () => favorites.read().value?.isEmpty == true,
          what: 'Favorites stream after removal',
        );
        final favsAfterRemove = h.container
            .read(favoriteTrackIdsProvider)
            .value!;
        expect(favsAfterRemove, isEmpty);

        await unmountApp(tester);
      },
    );
  });

  group('Song menu 3-line header', () {
    testWidgets(
      'keeps constant 3-line height when lines are empty and colours removed plugin line in error',
      (tester) async {
        const art = TrackArt.local(coverKey: null, seed: 'x');
        final full = songMenuHeader(
          l10n,
          title: 'Blinding Lights',
          art: art,
          artist: 'The Weeknd',
          remote: true,
          sourceName: 'Audius',
          duration: const Duration(minutes: 3, seconds: 20),
        );
        final sparse = songMenuHeader(l10n, title: 'Sparse', art: art);
        final gone = songMenuHeader(
          l10n,
          title: 'Blinding Lights',
          art: art,
          artist: 'The Weeknd',
          remote: true,
          sourceName: 'Audius',
          duration: const Duration(minutes: 3, seconds: 20),
          pluginGone: true,
        );
        final goneNoSource = songMenuHeader(
          l10n,
          title: 'Mystery Track',
          art: art,
          artist: 'The Weeknd',
          remote: true,
          duration: const Duration(minutes: 3, seconds: 20),
          pluginGone: true,
        );

        final fullKey = GlobalKey();
        final sparseKey = GlobalKey();
        final goneKey = GlobalKey();
        final goneNoSourceKey = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: SizedBox(
                  width: 360,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MenuHeaderView(key: fullKey, header: full),
                      MenuHeaderView(key: sparseKey, header: sparse),
                      MenuHeaderView(key: goneKey, header: gone),
                      MenuHeaderView(
                        key: goneNoSourceKey,
                        header: goneNoSource,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scheme = Theme.of(tester.element(find.byKey(fullKey)))
            .colorScheme;
        // Empty artist / duration still reserve the exact same 3-line height.
        expect(
          tester.getSize(find.byKey(sparseKey)).height,
          tester.getSize(find.byKey(fullKey)).height,
        );
        // Normal remote line 3 uses onSurfaceVariant.
        final normalLine3 = tester.widget<Text>(find.text('3:20 · Audius'));
        expect(normalLine3.style?.color, scheme.onSurfaceVariant);
        expect(normalLine3.maxLines, 1);
        expect(normalLine3.overflow, TextOverflow.ellipsis);
        // Removed plugin line 3 uses error colour without strikethrough.
        final goneLine3 = tester.widget<Text>(
          find.text('3:20 · Plugin removed · Audius'),
        );
        expect(goneLine3.style?.color, scheme.error);
        expect(goneLine3.style?.decoration, isNot(TextDecoration.lineThrough));
        // Removed plugin with unknown source still shows "m:ss · Plugin removed" in error.
        final goneBareLine3 = tester.widget<Text>(
          find.text('3:20 · Plugin removed'),
        );
        expect(goneBareLine3.style?.color, scheme.error);
        expect(
          goneBareLine3.style?.decoration,
          isNot(TextDecoration.lineThrough),
        );
      },
    );

    testWidgets(
      'renders cloud track status text and colour (error vs onSurfaceVariant) matching list rows',
      (tester) async {
        const art = TrackArt.local(coverKey: null, seed: 'x');
        const duration = Duration(minutes: 6, seconds: 18);
        final cases = <(CloudAvailability, String, String, bool)>[
          (
            CloudAvailability.gone,
            'Navidrome',
            '6:18 · No longer on Navidrome',
            true,
          ),
          (
            CloudAvailability.needsLogin,
            'Navidrome',
            '6:18 · Sign in again · Navidrome',
            true,
          ),
          (
            CloudAvailability.unreachable,
            'Rclone',
            '6:18 · Can’t connect · Rclone',
            false,
          ),
          (
            CloudAvailability.offline,
            'Rclone',
            '6:18 · Network required · Rclone',
            false,
          ),
          (
            CloudAvailability.removed,
            'Rclone',
            '6:18 · Account deleted · Rclone',
            false,
          ),
        ];
        final headers = [
          for (final (availability, name, _, _) in cases)
            songMenuHeader(
              l10n,
              title: 'Moon',
              art: art,
              artist: 'Fixture',
              remote: true,
              sourceName: name,
              duration: duration,
              block: cloudTrackBlock(l10n, (
                uid: 'src:1',
                kind: 'subsonic',
                name: name,
                availability: availability,
                block: null,
                refreshesSongs: false,
              )),
            ),
        ];
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: SizedBox(
                  width: 360,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final h in headers) MenuHeaderView(header: h),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scheme = Theme.of(
          tester.element(find.byType(MenuHeaderView).first),
        ).colorScheme;
        for (final (availability, _, expectedText, expectError) in cases) {
          final line3 = tester.widget<Text>(find.text(expectedText));
          expect(
            line3.style?.color,
            expectError ? scheme.error : scheme.onSurfaceVariant,
            reason: availability.name,
          );
        }
      },
    );
  });

  group('Labels depend on platform capability, not viewport width', () {
    for (final width in [400.0, 1300.0]) {
      testWidgets('Unavailable delete actions stay hidden at width $width', (
        tester,
      ) async {
        final h = await pumpLibrary(
          tester,
          initial: '/library/songs',
          width: width,
          height: 844,
          playback: FakePlaybackCommands(),
          overrides: [
            fileManagerProvider.overrideWithValue(
              FakeFileManager(canReveal: false, canTrash: false),
            ),
          ],
        );
        await addAlbum(h, 'Blue', 'Zed', year: 2001);
        await h.settle(tester);

        await tester.tap(find.byIcon(KIcons.moreVert).first);
        await pumpMenu(tester);
        expect(find.text('Advanced'), findsNothing);
        expect(find.text('Remove from library'), findsOneWidget);
        expect(find.text('Delete files from device'), findsNothing);
        expect(find.text('Move files to Trash'), findsNothing);
        await unmountApp(tester);
      });

      testWidgets(
        'CoverDialogHead uses one "Choose image from device…" label at width $width',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: CoverDialogHead(itemName: 'Blue', onPick: () {}),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byTooltip('Choose image from device…'), findsOneWidget);
          expect(find.byTooltip('Choose image…'), findsNothing);
        },
      );
    }
  });

  group('presentMenuPage loading guard recovery', () {
    testWidgets(
      'throwing before _loading is set leaves subsequent presentMenuPage calls working',
      (tester) async {
        late BuildContext bareContext;
        late BuildContext validContext;
        final container = ProviderContainer();
        addTearDown(container.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Column(
              children: [
                // Outside ProviderScope: calling presentMenuPage throws StateError.
                Builder(
                  builder: (c) {
                    bareContext = c;
                    return const SizedBox();
                  },
                ),
                UncontrolledProviderScope(
                  container: container,
                  child: Builder(
                    builder: (c) {
                      validContext = c;
                      return const SizedBox();
                    },
                  ),
                ),
              ],
            ),
          ),
        );

        expect(
          () => presentMenuPage(
            bareContext,
            (_, _) async => throw UnimplementedError(),
          ),
          throwsStateError,
        );

        var secondBuilt = false;
        final second = presentMenuPage(validContext, (c, root) async {
          secondBuilt = true;
          final runner = MenuActionRunner(c, root);
          final page = KMenuPage(header: const Text('OK'), groups: const []);
          return (page, runner);
        });
        await tester.pumpAndSettle();
        expect(secondBuilt, isTrue);
        expect(find.text('OK'), findsOneWidget);
        Navigator.of(validContext, rootNavigator: true).pop();
        await tester.pumpAndSettle();
        await second;
      },
    );

    testWidgets(
      'P1: closing a parent sheet while presentMenuPage is loading cancels the stacked menu and fires cleanup/onMenuDisposed',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        final container = ProviderContainer();
        addTearDown(container.dispose);
        final load = Completer<void>();
        var cleaned = false;
        var disposed = false;
        late BuildContext sheetContext;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => TextButton(
                    onPressed: () {
                      unawaited(
                        showKSheet<void>(
                          ctx,
                          builder: (sCtx) {
                            sheetContext = sCtx;
                            return const SizedBox(
                              height: 200,
                              child: Center(child: Text('Queue sheet')),
                            );
                          },
                        ),
                      );
                    },
                    child: const Text('open-sheet'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('open-sheet'));
        await tester.pumpAndSettle();
        expect(find.text('Queue sheet'), findsOneWidget);

        var done = false;
        unawaited(
          presentMenuPage(
            sheetContext,
            (c, root) async {
              await load.future;
              final runner = MenuActionRunner(c, root);
              final page = KMenuPage(
                header: const Text('Orphan menu'),
                groups: const [],
              );
              return (page, runner);
            },
            cleanup: () => cleaned = true,
            onMenuDisposed: () => disposed = true,
          ).whenComplete(() => done = true),
        );

        // Close the parent sheet while presentMenuPage is still loading.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Queue sheet'), findsNothing);

        load.complete();
        await tester.pumpAndSettle();

        expect(find.text('Orphan menu'), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
        expect(done, isTrue);
        expect(cleaned, isTrue);
        expect(disposed, isTrue);
      },
    );
  });
}
