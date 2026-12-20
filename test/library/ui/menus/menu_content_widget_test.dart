import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/ui/covers/cover_dialog_head.dart';
import 'package:hilody/src/library/ui/menus/copy_menu.dart';
import 'package:hilody/src/library/ui/menus/menu_action_runner.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/menu_page_presenter.dart';
import 'package:hilody/src/library/ui/menus/menu_renderer.dart';
import 'package:hilody/src/library/ui/menus/online_song_menu_spec.dart';
import 'package:hilody/src/library/ui/menus/open_menu.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/library/ui/menus/song_menu_header.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_art.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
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
      'collection Favorite all toggles in place through openAlbumMenu and real KMenuActionBar',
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
        expect(find.text('Favorite all'), findsOneWidget);
        expect(find.text('Favorited'), findsNothing);

        // Tap Favorite all -> stays open, flips live to Favorited, all tracks favorited.
        await tester.tap(find.text('Favorite all'));
        await settleIo(tester);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.text('Favorited'), findsOneWidget);
        final favsAfterAdd = h.container.read(favoriteTrackIdsProvider).value!;
        expect(favsAfterAdd, hasLength(2));

        // Clear the "Added 2 to Favorites" SnackBar so the action bar below it
        // can be tapped directly.
        ScaffoldMessenger.of(context).removeCurrentSnackBar();
        await tester.pump();

        // Tap Favorited -> stays open, flips back to Favorite all, all tracks unfavorited.
        await tester.tap(find.text('Favorited'));
        await settleIo(tester);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.text('Favorite all'), findsOneWidget);
        final favsAfterRemove = h.container
            .read(favoriteTrackIdsProvider)
            .value!;
        expect(favsAfterRemove, isEmpty);

        await unmountApp(tester);
      },
    );
  });

  group('Plugin link loading row in Copy sub-page', () {
    testWidgets(
      'shows skeleton + loading subtitle, resolves to URL with zero height jump, and copies',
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

        final liveLink = ValueNotifier<CopyLinkState>(const CopyLinkLoading());
        addTearDown(liveLink.dispose);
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

        final spec = buildOnlineSongMenuSpec(
          info: TrackInfo(
            id: TrackId(9),
            title: 'Blinding Lights',
            status: TrackAvailability.remote,
            relPath: 'r1',
            artist: 'The Weeknd',
            album: 'After Hours',
            durationMs: 200000,
            remote: const RemoteTrackInfo(
              sourceId: 2,
              installId: 'audius',
              locator: 'r1',
            ),
          ),
          trackLinks: trackLinks(
            artists: const ['The Weeknd'],
            album: 'After Hours',
            folder: null,
            sourceName: 'Audius',
          ),
          favorite: false,
          selected: false,
          inLibrary: true,
          facts: OnlineMenuFacts(
            state: TrackSourceState.available,
            sourceName: 'Audius',
            liveLink: liveLink,
            openLink: (_, _) async {},
          ),
          origin: const MenuOrigin.list(),
          env: env(),
        );
        final runner = MenuActionRunner(container, root);
        final page = renderMenu(spec, l10n, runner);
        final menu = showKLayeredMenu(root, root: page);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Copy'));
        await tester.pumpAndSettle();

        expect(find.byType(KSkeletonLine), findsOneWidget);
        expect(find.text('Audius link · loading…'), findsOneWidget);
        final linkTile = find.ancestor(
          of: find.text('Audius link · loading…'),
          matching: find.byType(InkWell),
        );
        final loadingHeight = tester.getSize(linkTile).height;

        // Tapping while loading does not close or copy.
        await tester.tap(linkTile);
        await tester.pump();
        expect(copied, isEmpty);
        expect(find.byType(BottomSheet), findsOneWidget);

        // Resolve link -> skeleton replaced by URL with exact same row height.
        const resolvedUrl = 'https://audius.co/x';
        liveLink.value = const CopyLinkReady(resolvedUrl);
        await tester.pump();
        expect(find.byType(KSkeletonLine), findsNothing);
        expect(find.text(resolvedUrl), findsOneWidget);
        expect(find.text('Audius link'), findsOneWidget);
        final readyHeight = tester
            .getSize(
              find.ancestor(
                of: find.text(resolvedUrl),
                matching: find.byType(InkWell),
              ),
            )
            .height;
        expect(readyHeight, closeTo(loadingHeight, 0.5));

        // Tapping now copies the resolved URL and closes the menu.
        await tester.tap(find.text(resolvedUrl));
        await tester.pumpAndSettle();
        await menu;
        expect(copied, [resolvedUrl]);
        expect(find.text('Copied'), findsOneWidget);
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

        final fullKey = GlobalKey();
        final sparseKey = GlobalKey();
        final goneKey = GlobalKey();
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
