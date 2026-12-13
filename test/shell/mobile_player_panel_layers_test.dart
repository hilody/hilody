import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/ai/ui/chat_host.dart';
import 'package:kanaru/src/extension/state/extension_providers.dart';
import 'package:kanaru/src/extension/state/extension_registry.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:kanaru/src/shell/ui/mobile_player_panel_layers.dart';
import 'package:kanaru/src/shell/ui/mobile_shell.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../playback/support/ui_host.dart';
import '../support/async_settle.dart';
import 'support/player_panel_harness.dart';

Future<UiHost> _pumpToastHost(WidgetTester tester) async {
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
              path: '/shell',
              builder: (_, _) => const Center(child: Text('shell page')),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: chatPath,
      builder: (_, _) => const Scaffold(body: Center(child: Text('chat page'))),
    ),
  ];

  final host = await pumpWithPlayer(
    tester,
    const SizedBox(),
    routes: routes,
    size: const Size(393, 873),
    overrides: [
      extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
    ],
  );
  host.router!.go('/shell');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await settleIo(tester);
  return host;
}

HeroMode _coveredHeroMode(WidgetTester tester) => tester.widget<HeroMode>(
  find.descendant(
    of: find.byType(PanelCoveredLayer),
    matching: find.byType(HeroMode),
  ),
);

void main() {
  group('toasts over the player panel', () {
    testWidgets(
      'toast showing across panel open, sheet, chat and mid-drag never throws and disables lower HeroMode',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final host = await _pumpToastHost(tester);
          expect(_coveredHeroMode(tester).enabled, isTrue);

          // Raise a toast on the shell, then open the player panel.
          showAppSnackBar(
            tester.element(find.text('shell page')),
            'Saved toast',
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          expect(find.bySemanticsLabel('Saved toast'), findsOneWidget);

          await openNowPlaying(tester);
          expect(tester.takeException(), isNull);
          expect(_coveredHeroMode(tester).enabled, isFalse);
          expect(find.bySemanticsLabel('Saved toast'), findsOneWidget);

          // Push a modal sheet above the open panel while the toast is showing.
          unawaited(
            showModalBottomSheet<void>(
              context: tester.element(find.byType(MobileNowPlaying)),
              builder: (_) => const SizedBox(height: 120, child: Text('sheet')),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull);
          await tester.binding.handlePopRoute();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          // Push /chat above the panel while the toast is showing.
          unawaited(host.router!.push(chatPath));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull);
          host.router!.pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          // Close the panel and test a fresh toast mid-drag at value ~0.5.
          panelState(tester).goTo(0);
          await tester.pump();
          await settlePanel(tester);
          expect(_coveredHeroMode(tester).enabled, isTrue);

          showAppSnackBar(
            tester.element(find.text('shell page')),
            'Mid-drag toast',
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));

          final card = tester.getRect(find.byType(MiniPlayer));
          final g = await tester.startGesture(card.center);
          await g.moveBy(Offset(0, -card.top * 0.5));
          await tester.pump();
          expect(panelState(tester).value, greaterThan(0.2));
          expect(panelState(tester).value, lessThan(0.8));
          expect(_coveredHeroMode(tester).enabled, isFalse);
          expect(tester.takeException(), isNull);

          await g.up();
          await settlePanel(tester);
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );
  });
}
