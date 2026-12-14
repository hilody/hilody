import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/extension/state/extension_providers.dart';
import 'package:kanaru/src/extension/state/extension_registry.dart';
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:kanaru/src/shell/ui/app_shell.dart';
import 'package:kanaru/src/shell/ui/desktop_now_playing_overlay.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import '../support/lyrics_block.dart';
import '../support/song_with_lyrics.dart';

Future<UiHost> _pumpShell(
  WidgetTester tester, {
  required Size size,
  List<Override> overrides = const [],
}) async {
  final routes = <RouteBase>[
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => AppShell(navigationShell: shell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/home', builder: (_, _) => const Text('home')),
          ],
        ),
      ],
    ),
  ];
  final host = await pumpWithPlayer(
    tester,
    const SizedBox(),
    routes: routes,
    overrides: [
      extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
      ...overrides,
    ],
    size: size,
  );
  host.router!.go('/home');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await settleIo(tester);
  return host;
}

Future<void> _resize(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 900);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('widening past 1200 hands over to the desktop panel once', (
    tester,
  ) async {
    final host = await _pumpShell(tester, size: const Size(800, 900));
    await openNowPlaying(tester);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    expect(host.container.read(nowPlayingPanelProvider).open, isTrue);

    // A resize drag back and forth across the limit.
    for (final width in [1300.0, 800.0, 1300.0, 800.0, 1300.0]) {
      await _resize(tester, width);
    }
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(find.byType(DesktopNowPlayingOverlay), findsOneWidget);
    expect(host.container.read(nowPlayingPanelProvider).open, isTrue);
    expect(host.router!.canPop(), isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the panel stays open after the window turns wide', (
    tester,
  ) async {
    final host = await _pumpShell(tester, size: const Size(800, 900));
    host.container.read(nowPlayingPanelProvider.notifier).open();
    host.container.read(nowPlayingPanelProvider.notifier).close();
    await tester.pump();
    await openNowPlaying(tester);
    await _resize(tester, 1300);
    expect(host.container.read(nowPlayingPanelProvider).open, isTrue);
    expect(find.byType(DesktopNowPlayingOverlay), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'opening at desktop width shows the desktop overlay, not mobile',
    (tester) async {
      final host = await _pumpShell(tester, size: const Size(1300, 900));
      host.container.read(nowPlayingPanelProvider.notifier).open();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(MobileNowPlaying), findsNothing);
      expect(find.byType(DesktopNowPlayingOverlay), findsOneWidget);
      expect(host.container.read(nowPlayingPanelProvider).open, isTrue);
      expect(host.router!.canPop(), isFalse);
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'widening with the lyrics screen open removes it with the panel',
    (tester) async {
      final host = await _pumpShell(
        tester,
        size: const Size(800, 900),
        overrides: songWithLyrics(),
      );
      await openNowPlaying(tester);
      await tapLyrics(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LyricsScreen), findsOneWidget);

      await _resize(tester, 1300);
      expect(find.byType(LyricsScreen), findsNothing);
      expect(find.byType(MobileNowPlaying), findsNothing);
      expect(find.byType(DesktopNowPlayingOverlay), findsOneWidget);
      expect(host.container.read(nowPlayingPanelProvider).open, isTrue);
      expect(host.router!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
