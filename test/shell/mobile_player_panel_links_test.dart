import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/ui/queue/queue_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_stage.dart';
import 'package:hilody/src/screens/plugins/plugin_paths.dart';
import 'package:hilody/src/shell/ui/app_shell.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody/src/shell/ui/desktop_now_playing_overlay.dart';
import 'package:hilody/src/shell/ui/mobile_shell.dart';
import 'package:hilody/src/shell/ui/playback_notice_listener.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../playback/support/ui_host.dart';
import '../screens/now_playing/support/song_menu_pump.dart' show menuLoads;
import '../support/async_settle.dart';
import '../support/icon_button_finders.dart';
import 'support/player_panel_harness.dart';

const _albumName = 'Alb';
const _artistName = 'Art One';
final _albumLocation = LibraryLocations.album(
  AlbumKey(groupKey(_artistName), groupKey(_albumName)),
);

Future<UiHost> _pumpLinksHost(WidgetTester tester) async {
  final routes = <RouteBase>[
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => MobileShell(
        navigationShell: shell,
        items: const [],
        selectionBar: const SizedBox.shrink(),
      ),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/library/songs',
              builder: (_, _) => const Center(child: Text('songs page')),
            ),
            GoRoute(
              path: '/library/albums/:album',
              builder: (_, _) => const Center(child: Text('album page')),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/playlists',
              builder: (_, _) => const Center(child: Text('playlists page')),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/settings',
              builder: (_, _) => const Center(child: Text('settings page')),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: chatPath,
      builder: (_, _) => const Scaffold(body: Center(child: Text('chat page'))),
    ),
    GoRoute(
      path: '/settings/plugins/p/:installId',
      builder: (_, s) => Scaffold(
        body: Center(child: Text('plugin ${s.pathParameters['installId']}')),
      ),
    ),
  ];

  late final UiHost host;
  host = await pumpWithPlayer(
    tester,
    const SizedBox(),
    routes: routes,
    size: const Size(393, 873),
    play: false,
    overrides: [
      extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
      chatHostProvider.overrideWith(
        (ref) => ChatHostShell(ref, () => host.router!),
      ),
    ],
  );
  await host.run(tester, () async {
    await host.h.db.customStatement(
      "UPDATE tracks SET album = '$_albumName', artist = '$_artistName', "
      "album_title_key = 'alb', album_artist_key = 'art one' "
      "WHERE title = 'T0'",
    );
    await host.h.db.customStatement(
      'INSERT INTO track_artists (track_id, artist_key, artist_name, '
      "position) VALUES (${host.h.tracks[0].value}, 'art one', '$_artistName', 0)",
    );
    await host.h.play();
  });
  host.router!.go('/library/songs');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await settleIo(tester);
  return host;
}

String _location(UiHost host) =>
    host.router!.routerDelegate.currentConfiguration.last.matchedLocation;

void main() {
  testWidgets('song menu link closes the panel and opens the album', (
    tester,
  ) async {
    final host = await _pumpLinksHost(tester);
    await openNowPlaying(tester);

    await tester.tap(byIconButton('More').first);
    await menuLoads(tester);
    await tester.scrollUntilVisible(
      find.text('Go to'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go to'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet).last,
        matching: find.text(_albumName),
      ),
    );
    await tester.pump();
    await settlePanel(tester);

    expect(panelState(tester).stage, 0);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(_location(host), _albumLocation);
    expect(find.text('album page'), findsOneWidget);
  });

  testWidgets('song info link closes the panel and opens the album', (
    tester,
  ) async {
    final host = await _pumpLinksHost(tester);
    await openNowPlaying(tester);

    // Tapping the title block opens Song info.
    await tester.tap(find.text('T0'));
    await tester.pump();
    // A page's way in starts at its first moving frame.
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 500));
    await settleIo(tester);
    expect(find.byType(SongInfoView), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(SongInfoView),
        matching: find.text(_albumName),
      ),
    );
    await tester.pump();
    await settlePanel(tester);
    await tester.pump(const Duration(milliseconds: 400));

    expect(panelState(tester).stage, 0);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(_location(host), _albumLocation);
    expect(find.text('album page'), findsOneWidget);
    // Drift closes the released song info query on a zero-duration timer.
    await tester.pump(Duration.zero);
  });

  testWidgets(
    'queue row Go to album with the album already behind closes panel and queue once',
    (tester) async {
      final host = await _pumpLinksHost(tester);
      host.router!.go(_albumLocation);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(_location(host), _albumLocation);

      await openNowPlaying(tester);
      await tester.ensureVisible(byQueueCard());
      await tester.pump();
      await tester.tap(byQueueCard());
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await settleIo(tester);
      expect(find.byType(QueueStage), findsOneWidget);

      await tester.tap(
        find
            .descendant(
              of: find.byType(QueueRow).first,
              matching: find.byIcon(KIcons.moreVert),
            )
            .first,
      );
      await menuLoads(tester, until: find.text('Go to'));
      await tester.tap(find.text('Go to'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet).last,
          matching: find.text(_albumName),
        ),
      );
      await tester.pump();
      await settlePanel(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(panelState(tester).stage, 0);
      expect(find.byType(QueueStage), findsNothing);
      expect(find.byType(MobileNowPlaying), findsNothing);
      expect(_location(host), _albumLocation);
      final albumMatches = host
          .router!
          .routerDelegate
          .currentConfiguration
          .matches
          .where((m) => m.matchedLocation == _albumLocation)
          .length;
      expect(albumMatches, 1);
      expect(find.text('album page'), findsOneWidget);
    },
  );

  testWidgets(
    'queue emptied while song info is open keeps info usable and its link opens the page',
    (tester) async {
      final host = await _pumpLinksHost(tester);
      await openNowPlaying(tester);

      await tester.tap(find.text('T0'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await settleIo(tester);
      expect(find.byType(SongInfoView), findsOneWidget);

      // Empty the queue underneath Song info: panel collapses, info stays open.
      await host.run(tester, host.h.c.clearQueue);
      await settleIo(tester);
      await settlePanel(tester);
      expect(panelState(tester).stage, 0);
      expect(find.byType(MobileNowPlaying), findsNothing);
      expect(find.byType(SongInfoView), findsOneWidget);

      // Following the album link from Song info still works cleanly.
      await tester.tap(
        find.descendant(
          of: find.byType(SongInfoView),
          matching: find.text(_albumName),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(_location(host), _albumLocation);
      expect(find.text('album page'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 1));
    },
  );

  group('router safety net', () {
    testWidgets(
      'pushing an album inside the shell while open closes the panel',
      (tester) async {
        final host = await _pumpLinksHost(tester);
        await openNowPlaying(tester);

        unawaited(host.router!.push(_albumLocation));
        await tester.pump();
        await settlePanel(tester);

        expect(panelState(tester).stage, 0);
        expect(find.byType(MobileNowPlaying), findsNothing);
        expect(_location(host), _albumLocation);
      },
    );

    testWidgets('switching tabs while open closes the panel', (tester) async {
      final host = await _pumpLinksHost(tester);
      await openNowPlaying(tester);

      host.router!.go('/playlists');
      await tester.pump();
      await settlePanel(tester);

      expect(panelState(tester).stage, 0);
      expect(find.byType(MobileNowPlaying), findsNothing);
      expect(_location(host), '/playlists');
    });

    testWidgets('go to the same location keeps the panel open', (tester) async {
      final host = await _pumpLinksHost(tester);
      await openNowPlaying(tester);

      host.router!.go('/library/songs');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(panelState(tester).stage, 1);
      expect(find.byType(MobileNowPlaying), findsOneWidget);
    });

    testWidgets('pushing /chat above the shell keeps the panel open', (
      tester,
    ) async {
      final host = await _pumpLinksHost(tester);
      await openNowPlaying(tester);

      unawaited(host.router!.push(chatPath));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('chat page'), findsOneWidget);
      expect(host.container.read(nowPlayingPanelProvider).open, isTrue);
      expect(panelState(tester).stage, 1);
    });
  });

  testWidgets('chat openSettings to a playlist page closes the panel', (
    tester,
  ) async {
    final host = await _pumpLinksHost(tester);
    await openNowPlaying(tester);
    unawaited(host.router!.push(chatPath));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    host.container.read(chatHostProvider).openSettings('/playlists');
    await tester.pump();
    await settlePanel(tester);

    expect(panelState(tester).stage, 0);
    expect(host.container.read(nowPlayingPanelProvider).open, isFalse);
    expect(_location(host), '/playlists');
  });

  testWidgets(
    'notice action Open settings while open closes the panel and opens the plugin page',
    (tester) async {
      final host = await _pumpLinksHost(tester);
      await openNowPlaying(tester);

      final ctx = tester.element(find.byType(MobileNowPlaying));
      showPlaybackNotice(
        ctx,
        const PausedNeedsConfig(sourceName: 'Demo', installId: 'demo'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.text('Open settings'));
      await tester.pump();
      await settlePanel(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(panelState(tester).stage, 0);
      expect(host.container.read(nowPlayingPanelProvider).open, isFalse);
      expect(_location(host), PluginPaths.plugin('demo'));
      expect(find.text('plugin demo'), findsOneWidget);
    },
  );

  group('lyrics with the player panel', () {
    testWidgets(
      'following a lyrics link to Settings closes lyrics and panel and shows Settings',
      (tester) async {
        final host = await _pumpLinksHost(tester);
        await openNowPlaying(tester);

        tester
            .widget<MobileNowPlaying>(find.byType(MobileNowPlaying))
            .onOpenLyrics!();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(LyricsScreen), findsOneWidget);

        // Mirrors the five lyrics links (close panel, then go to Settings).
        host.container.read(nowPlayingPanelProvider.notifier).close();
        host.router!.go('/settings');
        await tester.pump();
        await settlePanel(tester);
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byType(LyricsScreen), findsNothing);
        expect(find.byType(MobileNowPlaying), findsNothing);
        expect(panelState(tester).stage, 0);
        expect(_location(host), '/settings');
        expect(find.text('settings page'), findsOneWidget);
      },
    );

    testWidgets(
      'widening from 800 to 1280 with lyrics open removes lyrics and shows the desktop overlay',
      (tester) async {
        final routes = <RouteBase>[
          StatefulShellRoute.indexedStack(
            builder: (context, state, shell) =>
                AppShell(navigationShell: shell),
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/home',
                    builder: (_, _) => const Center(child: Text('home page')),
                  ),
                ],
              ),
            ],
          ),
        ];

        final host = await pumpWithPlayer(
          tester,
          const SizedBox(),
          routes: routes,
          size: const Size(800, 900),
          overrides: [
            extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
          ],
        );
        host.router!.go('/home');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await settleIo(tester);

        await openNowPlaying(tester);
        tester
            .widget<MobileNowPlaying>(find.byType(MobileNowPlaying))
            .onOpenLyrics!();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(LyricsScreen), findsOneWidget);

        tester.view.physicalSize = const Size(1280, 900);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await settleIo(tester);

        expect(find.byType(LyricsScreen), findsNothing);
        expect(find.byType(MobileNowPlaying), findsNothing);
        expect(host.container.read(nowPlayingPanelProvider).open, isTrue);
        expect(find.byType(DesktopNowPlayingOverlay), findsOneWidget);
      },
    );
  });
}
