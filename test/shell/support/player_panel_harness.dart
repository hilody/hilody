// What material_ui builds on; only to read and set it here.
// ignore: depend_on_referenced_packages
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTheme;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/shell/ui/mobile_player_panel.dart';
import 'package:hilody/src/shell/ui/mobile_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../playback/support/ui_host.dart';
import '../../support/async_settle.dart';

final _settingsItem = NavItem(
  id: 'settings',
  path: '/settings',
  icon: KIcons.settings,
  selectedIcon: KIcons.settings,
  label: (_) => 'Settings',
  order: 99,
  footer: true,
);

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
  Widget selectionBar = const SizedBox.shrink(),
  ScrollController? libraryScroll,
  ValueNotifier<Brightness>? brightness,
  List<RouteBase> shellRoutes = const [],
  List<RouteBase> rootRoutes = const [],
  List<Override> overrides = const [],
  ExtensionRegistry? registry,
}) async {
  final routes = <RouteBase>[
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) {
        Widget mobileShell = MobileShell(
          navigationShell: shell,
          items: const [],
          sidebarItems: [_settingsItem],
          selectionBar: selectionBar,
        );
        if (brightness != null) {
          final inner = mobileShell;
          mobileShell = ValueListenableBuilder<Brightness>(
            valueListenable: brightness,
            // As the app's own theme does, both the Material and the Cupertino
            // one: a `Theme` alone keeps the Cupertino theme above it.
            builder: (_, b, child) {
              final theme = buildHilodyTheme(brightness: b);
              return CupertinoTheme(
                data: MaterialBasedCupertinoThemeData(materialTheme: theme),
                child: Theme(data: theme, child: child!),
              );
            },
            child: inner,
          );
        }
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
            ...shellRoutes,
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/settings',
              builder: (_, _) => const Center(child: Text('Settings page')),
            ),
          ],
        ),
      ],
    ),
    ...rootRoutes,
  ];

  final host = await pumpWithPlayer(
    tester,
    const SizedBox(),
    routes: routes,
    size: size,
    textScale: textScale,
    play: play,
    overrides: [
      extensionRegistryProvider.overrideWithValue(
        registry ?? ExtensionRegistry(),
      ),
      ...overrides,
    ],
  );
  host.router!.go('/shell');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 900));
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

/// Collapses the page as its screen reader button does.
void collapsePlayer(WidgetTester tester) =>
    tester.widget<MobileNowPlaying>(find.byType(MobileNowPlaying)).onClose();

/// Taps the mini player card and settles the panel to Now Playing (stage 1).
Future<void> openNowPlaying(WidgetTester tester) async {
  expect(find.byType(MiniPlayer), findsOneWidget);
  await tester.tap(find.byType(MiniPlayer));
  await tester.pump();
  await settlePanel(tester);
  await settleIo(tester);
}
