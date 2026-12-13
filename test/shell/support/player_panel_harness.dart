import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/extension/state/extension_providers.dart';
import 'package:kanaru/src/extension/state/extension_registry.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/shell/ui/mobile_player_panel.dart';
import 'package:kanaru/src/shell/ui/mobile_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../../playback/support/ui_host.dart';
import '../../support/async_settle.dart';

/// Pumps the real [MobileShell] with a playing queue and the player panel
/// wired in. Optionally supplies [shellBody] (defaults to a scrollable list so
/// page-behind scroll & render tests can inspect it).
Future<UiHost> pumpPlayerPanel(
  WidgetTester tester, {
  Size size = const Size(393, 873),
  double textScale = 1,
  bool reduceMotion = false,
  bool play = true,
  Widget? shellBody,
  ScrollController? libraryScroll,
  List<Override> overrides = const [],
}) async {
  final routes = <RouteBase>[
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) {
        final mobileShell = MobileShell(
          navigationShell: shell,
          items: const [],
          selectionBar: const SizedBox.shrink(),
        );
        if (!reduceMotion) return mobileShell;
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: mobileShell,
        );
      },
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/shell',
              builder: (_, _) =>
                  shellBody ??
                  ListView.builder(
                    controller: libraryScroll,
                    itemCount: 40,
                    itemExtent: 64,
                    itemBuilder: (_, i) => Text('Library row $i'),
                  ),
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
    size: size,
    textScale: textScale,
    play: play,
    overrides: [
      extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
      ...overrides,
    ],
  );
  host.router!.go('/shell');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await settleIo(tester);
  return host;
}

/// Returns the mounted [MobilePlayerPanelState] in the tree.
MobilePlayerPanelState panelState(WidgetTester tester) =>
    tester.state<MobilePlayerPanelState>(
      find.byType(MobilePlayerPanel, skipOffstage: false),
    );

/// Pumps frames until the panel settles (or up to [maxFrames]).
Future<void> settlePanel(WidgetTester tester, {int maxFrames = 60}) async {
  for (var i = 0; i < maxFrames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    if (find.byType(MobilePlayerPanel).evaluate().isEmpty) break;
    if (panelState(tester).settled.value) break;
  }
  await tester.pump(const Duration(milliseconds: 16));
  await tester.pump(const Duration(milliseconds: 1));
}

/// Taps the mini player card and settles the panel to Now Playing (stage 1).
Future<void> openNowPlaying(WidgetTester tester) async {
  expect(find.byType(MiniPlayer), findsOneWidget);
  await tester.tap(find.byType(MiniPlayer));
  await tester.pump();
  await settlePanel(tester);
  await settleIo(tester);
}
