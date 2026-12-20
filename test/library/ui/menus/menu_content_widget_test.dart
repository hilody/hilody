import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/ui/covers/cover_dialog_head.dart';
import 'package:hilody/src/library/ui/menus/album_menu.dart';
import 'package:hilody/src/library/ui/menus/menu_action_runner.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/menu_page_presenter.dart';
import 'package:hilody/src/library/ui/menus/menu_renderer.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_playback_commands.dart';
import '../support/detail_fixture.dart';
import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'menu_fakes.dart';
import 'menu_fixtures.dart';
import 'menu_pump.dart';

void main() {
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
            favoriteClosesWhenOn: true,
            favoriteToggle: (currentOn) => MenuAction.run((_) async {
              calls.add(!currentOn);
              if (!currentOn) fav.value = true;
            }),
          ),
        );
        final runner = MenuActionRunner(container, root);
        final page = renderMenu(spec, l10n, runner);
        final menu = showKLayeredMenu(root, root: page);
        await tester.pumpAndSettle();

        // Tap when OFF -> stays open and flips to Liked.
        await tester.tap(find.text('Favorite'));
        await tester.pumpAndSettle();
        expect(calls, [true]);
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.text('Liked'), findsOneWidget);

        // Tap when ON -> closes menu and runs removal.
        await tester.tap(find.text('Liked'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        await menu;
        expect(calls, [true, false]);
      },
    );

    testWidgets(
      'collection Favorite all toggles in place without closing menu',
      (tester) async {
        final fav = ValueNotifier<bool>(false);
        addTearDown(fav.dispose);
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

        final base = buildAlbumMenu(
          AlbumMenuData(
            album: albumSummary('Blue', 'Miles', tracks: 2),
            key: albumKeyOf('Blue', 'Miles'),
            ids: trackIds(2),
            folders: const [],
          ),
          const MenuOrigin.list(),
          env(),
        );
        final spec = base.copyWith(
          actionBar: MenuActionBarSpec(
            kind: MenuBarKind.collection,
            queueIds: trackIds(2),
            favoriteLive: fav,
            favoriteToggle: (currentOn) => MenuAction.run((_) async {
              fav.value = !currentOn;
            }),
            playlistAction: base.actionBar!.playlistAction,
          ),
        );
        final runner = MenuActionRunner(container, root);
        final page = renderMenu(spec, l10n, runner);
        unawaited(showKLayeredMenu(root, root: page));
        await tester.pumpAndSettle();

        expect(find.text('Like all'), findsOneWidget);
        await tester.tap(find.text('Like all'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.text('Liked'), findsOneWidget);
      },
    );
  });

  group('Labels depend on platform capability, not viewport width', () {
    for (final width in [400.0, 1300.0]) {
      testWidgets('Trash label follows FileManager.canTrash at width $width', (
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
        await tester.tap(find.text('Advanced'));
        await pumpMenu(tester);
        expect(find.text('Delete files from device'), findsOneWidget);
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

          expect(find.text('Choose image from device…'), findsOneWidget);
          expect(find.text('Choose image…'), findsNothing);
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
  });
}
