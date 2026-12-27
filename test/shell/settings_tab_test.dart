import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/plugins/plugin_paths.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/app_harness.dart';
import '../support/bottom_bar_finders.dart';
import '../support/icon_button_finders.dart';

Future<(ProviderContainer, GoRouter)> _pump(
  WidgetTester tester, {
  double width = 400,
}) async {
  final c = await pumpHilodyApp(
    tester,
    width: width,
    height: 800,
    overrides: [
      hasCurrentTrackProvider.overrideWith((ref) => true),
      // The real lookup drops ids that are not in the library.
      selectionSummaryProvider.overrideWith((ref) => const Stream.empty()),
      // Enough accounts of an unknown kind for their list to scroll.
      cloudAccountsProvider.overrideWith(
        (ref) => Stream.value([
          for (var i = 0; i < 20; i++)
            (
              uid: 'a$i',
              kind: 'gone',
              name: 'Account $i',
              account: null,
              root: null,
              addedAt: 0,
              lastScanAt: null,
            ),
        ]),
      ),
    ],
  );
  return (c, c.read(routerProvider));
}

void _expectDock({required bool shown}) {
  final matcher = shown ? findsOneWidget : findsNothing;
  expect(find.byType(MiniPlayer), matcher);
  expect(bottomBar(), matcher);
}

/// Scrolls the page's list to its end, pushes [over] and pops it: the list must
/// not move, and [last] must stay above the mini player.
Future<void> _expectEndKept(
  WidgetTester tester,
  GoRouter router, {
  required Finder last,
  required String over,
}) async {
  final list = find.byType(ListView);
  await tester.drag(list, const Offset(0, -5000));
  await tester.pumpAndSettle();
  final position = tester
      .state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)).first,
      )
      .position;
  final end = position.pixels;
  expect(end, greaterThan(0));
  final row = tester.getRect(last);

  router.push(over);
  await tester.pumpAndSettle();
  _expectDock(shown: false);
  router.pop();
  await tester.pumpAndSettle();

  expect(position.pixels, end);
  expect(tester.getRect(last), row);
  expect(
    row.bottom,
    lessThanOrEqualTo(tester.getTopLeft(find.byType(MiniPlayer)).dy),
  );
}

void main() {
  testWidgets('the Settings root is a tab: dock with Settings lit, menu in the '
      'header, no back, AI or Search', (tester) async {
    await _pump(tester);
    await openSettings(tester);
    _expectDock(shown: true);
    expect(bottomBarSelectedLabel(tester), 'Settings');
    expect(byIconButton('Menu'), findsOneWidget);
    expect(byIconButton('Back'), findsNothing);
    expect(byIconButton('Search'), findsNothing);
    expect(byIconButton('AI chat'), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('the selection panel hides on Settings and comes back whole', (
    tester,
  ) async {
    final (c, router) = await _pump(tester);
    c.read(librarySelectionProvider.notifier)
      ..toggle(const TrackId(1))
      ..toggle(const TrackId(2));
    await tester.pumpAndSettle();
    expect(find.byType(KSelectionPanel), findsOneWidget);

    router.go('/settings');
    await tester.pumpAndSettle();
    expect(find.byType(KSelectionPanel), findsNothing);

    router.go('/');
    await tester.pumpAndSettle();
    expect(find.byType(KSelectionPanel), findsOneWidget);
    expect(c.read(librarySelectionProvider).ids, hasLength(2));
    await unmountApp(tester);
  });

  testWidgets('a page below the root has no dock; pop and swipe back bring it '
      'back', (tester) async {
    final (_, router) = await _pump(tester);
    await openSettings(tester);

    router.push('/settings/appearance');
    await tester.pumpAndSettle();
    _expectDock(shown: false);
    router.pop();
    await tester.pumpAndSettle();
    _expectDock(shown: true);

    router.push('/settings/appearance');
    await tester.pumpAndSettle();
    await tester.timedDragFrom(
      const Offset(30, 400),
      const Offset(300, 0),
      const Duration(milliseconds: 100),
    );
    await tester.pumpAndSettle();
    _expectDock(shown: true);
    await unmountApp(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the root scrolled to its end stays there under a page', (
    tester,
  ) async {
    final (_, router) = await _pump(tester);
    await openSettings(tester);
    await _expectEndKept(
      tester,
      router,
      last: find.text('About'),
      over: '/settings/about',
    );
    await unmountApp(tester);
  });

  testWidgets('a list of another tab stays at its end under a plugin page', (
    tester,
  ) async {
    final (_, router) = await _pump(tester);
    router.go('/online/cloud/unsupported');
    await tester.pumpAndSettle();
    await _expectEndKept(
      tester,
      router,
      last: find.text('Account 19'),
      over: PluginPaths.plugin('x'),
    );
    await unmountApp(tester);
  });

  testWidgets('a list left in another tab stays at its end while a page below '
      'Settings is open', (tester) async {
    final (_, router) = await _pump(tester);
    router.go('/online/cloud/unsupported');
    await tester.pumpAndSettle();
    final list = find.byType(ListView);
    await tester.drag(list, const Offset(0, -5000));
    await tester.pumpAndSettle();
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        )
        .position;
    final end = position().pixels;

    router.go('/settings');
    await tester.pumpAndSettle();
    router.push('/settings/about');
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    router.go('/online/cloud/unsupported');
    await tester.pumpAndSettle();

    expect(position().pixels, end);
    await unmountApp(tester);
  });

  testWidgets('a plugin page pushed from Online has no dock until it is left', (
    tester,
  ) async {
    final (_, router) = await _pump(tester);
    router.go('/online');
    await tester.pumpAndSettle();
    final lit = bottomBarSelectedLabel(tester);

    router.push(PluginPaths.plugin('x'));
    await tester.pumpAndSettle();
    _expectDock(shown: false);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    _expectDock(shown: true);
    expect(bottomBarSelectedLabel(tester), lit);
    await unmountApp(tester);
  });

  testWidgets('wide: the root has the mini player and no bar', (tester) async {
    final (_, router) = await _pump(tester, width: 700);
    router.go('/settings');
    await tester.pumpAndSettle();
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(bottomBar(), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('Now Playing opens from the root mini player and closes back', (
    tester,
  ) async {
    final (c, router) = await _pump(tester);
    router.go('/settings');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();
    expect(c.read(nowPlayingPanelProvider).open, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(c.read(nowPlayingPanelProvider).open, isFalse);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/settings');
    _expectDock(shown: true);
    await unmountApp(tester);
  });
}
