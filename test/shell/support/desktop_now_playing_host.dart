import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/state/chat_core_provider.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/shell/state/nav_history.dart';
import 'package:hilody/src/shell/state/right_panel.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody/src/shell/ui/desktop_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/support/stand_in_chat_core.dart';
import '../../ai/ui/support/chat_ui_support.dart';
import '../../playback/support/controller_harness.dart';
import '../../playback/support/sleep_timer_harness.dart'
    show sleepTickerOverride;
import '../../playback/support/ui_host.dart';
import '../../support/async_settle.dart';
import '../../support/fake_scan_commands.dart';
import '../../support/player_phase_override.dart';

/// A [DesktopShell] on a real controller (in-memory database, fake engine),
/// with a list page at `/` and a second page at `/other`.
class DesktopHost extends UiHost {
  DesktopHost(
    super.h,
    super.container, {
    required this.routerRef,
    required this.chat,
  }) : super(router: routerRef);

  final GoRouter routerRef;

  /// The stand-in chat session behind the chat panel.
  final FakeChatSession chat;
  int pageTaps = 0;
}

Future<DesktopHost> pumpDesktopShell(
  WidgetTester tester, {
  Size size = const Size(1280, 800),

  /// Opens the right panel on the chat (over a stand-in session).
  bool withChat = false,
  bool play = true,

  /// What the player phase starts as; [PlayerPhase.notCreated] shows the shell
  /// before it created the player.
  PlayerPhase playerPhase = PlayerPhase.ready,

  /// Settings written before the shell starts (a panel saved open).
  Map<String, Object?> savedSettings = const {},
  List<Override> overrides = const [],

  /// The registry the shell reads (nav items, top bar actions); empty when null.
  ExtensionRegistry? registry,

  /// Extra pages inside the shell (album and artist pages, for example).
  List<RouteBase> routes = const [],

  /// Plugin rows queued in front of the harness tracks (see [Harness.create]).
  int remoteTracks = 0,

  /// The port that plays plugin rows; null = remote rows cannot play.
  RemotePlayback? remote,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final h = (await tester.runAsync(
    () => Harness.create(remoteTracks: remoteTracks, remote: remote),
  ))!;
  for (final e in savedSettings.entries) {
    await tester.runAsync(() => h.settings.write(e.key, e.value));
  }
  late DesktopHost host;
  late GoRouter router;
  NavHistory? history;
  router = GoRouter(
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => DesktopShell(
          navigationShell: shell,
          items: const [],
          // One for the life of the shell, as in the app.
          history: history ??= NavHistory(router),
        ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => ListView(
                  key: const ValueKey('page list'),
                  children: [
                    for (var i = 0; i < 60; i++)
                      SizedBox(
                        height: 48,
                        child: GestureDetector(
                          onTap: () => host.pageTaps++,
                          child: Text('row $i'),
                        ),
                      ),
                  ],
                ),
              ),
              GoRoute(path: '/other', builder: (_, _) => const Text('other')),
              ...routes,
            ],
          ),
        ],
      ),
    ],
  );
  final extensions = registry ?? ExtensionRegistry();
  final chat = FakeChatSession();
  final container = ProviderContainer(
    overrides: [
      playerPhaseOverride(playerPhase),
      sleepTickerOverride(h),
      extensionRegistryProvider.overrideWithValue(extensions),
      playerControllerProvider.overrideWithValue(h.c),
      appDatabaseProvider.overrideWithValue(h.db),
      settingsStoreProvider.overrideWithValue(h.settings),
      scanStatusProvider.overrideWith((ref) => Stream.value(const ScanIdle())),
      libraryScanCommandsProvider.overrideWithValue(FakeScanCommands()),
      chatCoreProvider.overrideWithValue(StandInChatCore()),
      ...chatUiOverrides(session: chat),
      chatHostProvider.overrideWith((ref) => ChatHostShell(ref, () => router)),
      ...overrides,
    ],
  );
  host = DesktopHost(h, container, routerRef: router, chat: chat);
  addTearDown(() async {
    // Unmount first, so nothing builds against a disposed container.
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    router.dispose();
    await settleIo(tester);
    await tester.runAsync(h.close);
  });
  if (play) {
    await host.run(tester, h.play);
    await host.run(tester, h.c.pause);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pump();
  if (withChat) {
    container.read(rightPanelProvider.notifier).show(RightPanelKind.chat);
  }
  await tester.pump();
  await settleIo(tester);
  return host;
}

/// Pumps frames so a 500 ms slide finishes.
Future<void> settleSlide(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
