import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/extension/state/extension_providers.dart';
import 'package:kanaru/src/extension/state/extension_registry.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/playback/ui/queue/queue_row.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/queue_sheet.dart';
import 'package:kanaru/src/screens/now_playing/ui/now_playing_page.dart';
import 'package:kanaru/src/shell/ui/mobile_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../playback/support/ui_host.dart';
import '../support/async_settle.dart';
import '../support/icon_button_finders.dart';

/// The real [MobileShell] with its default mini player wiring (no `onOpen`
/// or `onOpenQueue` override) over a stand-in page.
final _routes = <RouteBase>[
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
            path: '/shell',
            builder: (_, _) => const Center(child: Text('shell page')),
          ),
        ],
      ),
    ],
  ),
  GoRoute(
    path: '/now-playing',
    builder: (context, state) => const NowPlayingPage(),
  ),
];

Future<UiHost> _open(WidgetTester tester) async {
  final host = await pumpWithPlayer(
    tester,
    const SizedBox(),
    routes: _routes,
    size: const Size(390, 844),
    overrides: [
      extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
    ],
  );
  host.router!.go('/shell');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await settleIo(tester);
  return host;
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

String _location(UiHost host) =>
    host.router!.routerDelegate.currentConfiguration.last.matchedLocation;

void main() {
  testWidgets('tapping the mini player opens Now Playing', (tester) async {
    final host = await _open(tester);
    expect(find.byType(MiniPlayer), findsOneWidget);
    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await _frames(tester);
    expect(_location(host), '/shell');
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    // Chevron returns to the shell page.
    await tester.tap(byIconButton('Minimise'));
    await tester.pump();
    await _frames(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(find.text('shell page'), findsOneWidget);
  });

  testWidgets('a long press on the mini player opens the queue sheet', (
    tester,
  ) async {
    final host = await _open(tester);
    await tester.longPress(find.byType(MiniPlayer));
    await tester.pump();
    await _frames(tester);
    await settleIo(tester);
    expect(find.byType(QueueSheetPage), findsOneWidget);
    expect(find.byType(QueueRow), findsWidgets);
    // A sheet, not a page: the location did not change.
    expect(_location(host), '/shell');
    await tester.binding.handlePopRoute();
    await tester.pump();
    await _frames(tester);
    expect(find.byType(QueueSheetPage), findsNothing);
  });

  testWidgets('swiping the mini player down removes it and the dock shrinks', (
    tester,
  ) async {
    final host = await _open(tester);
    // The page keeps clear of the dock: its bottom padding is the dock.
    double pageInset() =>
        MediaQuery.paddingOf(tester.element(find.text('shell page'))).bottom;
    final insetBefore = pageInset();
    expect(insetBefore, greaterThanOrEqualTo(MiniPlayer.height));
    final g = await tester.startGesture(tester.getCenter(find.text('T0')));
    await g.moveBy(const Offset(0, 70));
    await host.run(tester, g.up);
    await _frames(tester);
    await settleIo(tester);
    await _frames(tester);
    expect(find.byType(MiniPlayer), findsNothing);
    expect(host.h.c.queueState.items, isEmpty);
    expect(find.text('shell page'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(pageInset(), lessThan(insetBefore - MiniPlayer.height + 1));
  });
}
