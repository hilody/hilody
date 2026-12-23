import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/async_settle.dart';
import '../../support/player_phase_override.dart';
import 'controller_harness.dart';
import 'seek_style_fixtures.dart' show FakeInstalledSeekStyles;
import 'sleep_timer_harness.dart' show sleepTickerOverride;

/// A widget under test wired to a real [PlayerController] on an in-memory
/// database with a fake engine.
class UiHost {
  UiHost(this.h, this.container, {this.router});

  final Harness h;
  final ProviderContainer container;

  /// Set when the widget was pumped with [pumpWithPlayer]'s `routes`.
  final GoRouter? router;

  /// Taps [finder] in the real zone and waits for the controller to finish
  /// what the tap started, then pumps. A tap in the fake zone would leave the
  /// controller's database work waiting for real time.
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.runAsync(() async {
      await tester.tap(finder);
      await h.settle();
    });
    await tester.pump();
    await settleIo(tester);
  }

  /// Runs real async work (database, controller chain) outside fake time.
  Future<void> run(WidgetTester tester, Future<void> Function() body) async {
    await tester.runAsync(() async {
      await body();
      await h.settle();
    });
    await tester.pump();
    // A provider stream delivers after the first frame; its rebuild needs one more.
    await tester.pump();
  }
}

/// The generated delegates lack `material_ui`'s, which a `vi` test needs.
const _delegates = [
  ...AppLocalizations.localizationsDelegates,
  ...GlobalMaterialLocalizations.delegates,
];

/// Pumps [child] in a themed, localized app. With [play] the six harness
/// tracks are queued and the first one is current and playing. The player and
/// every provider it needs are overridden; [overrides] adds more.
Future<UiHost> pumpWithPlayer(
  WidgetTester tester,
  Widget child, {
  bool play = true,
  List<Override> overrides = const [],

  /// The installed seek bar skins (default: none), so the bar never needs
  /// the skin store stack.
  FakeInstalledSeekStyles? seekStyles,
  Size size = const Size(400, 800),
  Brightness brightness = Brightness.light,
  double textScale = 1,

  /// Extra routes: the app then runs on a `GoRouter` whose `/` shows [child].
  List<RouteBase>? routes,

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
  final container = ProviderContainer(
    overrides: [
      playerControllerProvider.overrideWithValue(h.c),
      playerPhaseOverride(),
      sleepTickerOverride(h),
      appDatabaseProvider.overrideWithValue(h.db),
      settingsStoreProvider.overrideWithValue(h.settings),
      (seekStyles ?? FakeInstalledSeekStyles(const [])).asOverride,
      ...overrides,
    ],
  );
  final router = routes == null
      ? null
      : GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Scaffold(body: child),
            ),
            ...routes,
          ],
        );
  final host = UiHost(h, container, router: router);
  addTearDown(() async {
    // A failed assertion can leave an active flight for settleIo to rebuild.
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await settleIo(tester);
    await tester.runAsync(h.close);
  });
  if (play) await host.run(tester, h.play);
  Widget scale(BuildContext context, Widget? app) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: app!,
  );
  final theme = buildHilodyTheme(brightness: brightness);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: router == null
          ? MaterialApp(
              theme: theme,
              localizationsDelegates: _delegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: scale,
              home: Scaffold(body: child),
            )
          : MaterialApp.router(
              theme: theme,
              localizationsDelegates: _delegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: scale,
              routerConfig: router,
            ),
    ),
  );
  await tester.pump();
  await settleIo(tester);
  return host;
}
