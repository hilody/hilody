import 'dart:async';

import 'package:flutter/rendering.dart' show SemanticsAction;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/shell/ui/app_shell.dart';
import 'package:hilody/src/shell/ui/mobile_player_panel_layers.dart';
import 'package:hilody/src/shell/ui/mobile_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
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
    of: find.byType(PanelCoveredLayer).first,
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
          expect(find.bySemanticsLabel('Saved toast'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          // Push /chat above the panel while the toast is showing.
          unawaited(host.router!.push(chatPath));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull);
          expect(find.bySemanticsLabel('Saved toast'), findsOneWidget);
          host.router!.pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));

          // Close the panel and test a fresh toast mid-drag at value ~0.5.
          panelState(tester).goTo(0);
          await tester.pump();
          await settlePanel(tester);
          expect(_coveredHeroMode(tester).enabled, isTrue);

          // The first toast would still queue ahead of the new one.
          ScaffoldMessenger.of(tester.element(find.text('shell page')))
              .clearSnackBars();
          await tester.pump();
          showAppSnackBar(
            tester.element(find.text('shell page')),
            'Mid-drag toast',
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));

          await tester.pump(const Duration(milliseconds: 600));
          final card = tester.getRect(find.byType(MiniPlayer));
          final g = await tester.startGesture(card.center);
          await g.moveBy(Offset(0, -card.top * 0.5));
          await tester.pump();
          expect(panelState(tester).value, greaterThan(0.2));
          expect(panelState(tester).value, lessThan(0.8));
          expect(_coveredHeroMode(tester).enabled, isFalse);
          // No semantics tree exists while a finger is down on the panel, so
          // the toast is checked as visible text here.
          expect(find.text('Mid-drag toast'), findsWidgets);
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

  group('focus, Esc and semantics', () {
    testWidgets('Esc closes the panel from 1 to 0 on a narrow Linux window', (
      tester,
    ) async {
      await pumpPlayerPanel(tester, size: const Size(480, 700));
      await openNowPlaying(tester);
      expect(panelState(tester).stage, 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await settlePanel(tester);

      expect(panelState(tester).stage, 0);
      expect(find.byType(MobileNowPlaying), findsNothing);
    });

    testWidgets(
      'focus moves into the panel when settled open and returns to the card on landing',
      (tester) async {
        await pumpPlayerPanel(tester, size: const Size(480, 700));
        // Focus the mini player card before opening.
        final cardFocus = Focus.of(
          tester.element(
            find.descendant(
              of: find.byType(MiniPlayer),
              matching: find.text('T0'),
            ),
          ),
        );
        cardFocus.requestFocus();
        await tester.pump();
        expect(cardFocus.hasFocus, isTrue);

        await openNowPlaying(tester);
        await tester.pump();
        final openFocus = FocusManager.instance.primaryFocus;
        expect(openFocus, isNotNull);
        expect(cardFocus.hasFocus, isFalse);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await settlePanel(tester);
        await tester.pump();
        expect(panelState(tester).stage, 0);
        expect(cardFocus.hasFocus, isTrue);
      },
    );

    testWidgets('a drag that springs back leaves focus where it was', (
      tester,
    ) async {
      final buttonFocus = FocusNode(debugLabel: 'pageButton');
      addTearDown(buttonFocus.dispose);

      await pumpPlayerPanel(
        tester,
        shellBody: Center(
          child: Focus(
            focusNode: buttonFocus,
            child: const Text('focusable page item'),
          ),
        ),
      );
      buttonFocus.requestFocus();
      await tester.pump();
      expect(buttonFocus.hasFocus, isTrue);

      final card = tester.getRect(find.byType(MiniPlayer));
      final g = await tester.startGesture(card.center);
      await g.moveBy(const Offset(0, -40));
      await tester.pump();
      await g.up();
      await settlePanel(tester);
      await tester.pump();

      expect(panelState(tester).stage, 0);
      expect(buttonFocus.hasFocus, isTrue);
    });

    testWidgets(
      'settled open excludes the shell layer from semantics and exposes a named dismissible scope',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await _pumpToastHost(tester);
          expect(find.bySemanticsLabel('shell page'), findsOneWidget);

          await openNowPlaying(tester);
          // Shell layer behind is excluded from semantics.
          expect(find.bySemanticsLabel('shell page'), findsNothing);

          final scope = find.bySemanticsLabel('Now playing');
          expect(scope, findsOneWidget);
          final node = tester.getSemantics(scope);
          expect(
            node.getSemanticsData().hasAction(SemanticsAction.dismiss),
            isTrue,
          );

          // Invoking the screen-reader dismiss action closes the panel.
          tester
              .renderObject(scope)
              .owner!
              .semanticsOwner!
              .performAction(node.id, SemanticsAction.dismiss);
          await tester.pump();
          await settlePanel(tester);
          expect(panelState(tester).stage, 0);
          expect(find.bySemanticsLabel('shell page'), findsOneWidget);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      '1280 -> 800 -> collapse -> 1280 leaves the desktop page tappable',
      (tester) async {
        var taps = 0;
        final routes = <RouteBase>[
          StatefulShellRoute.indexedStack(
            builder: (context, state, shell) =>
                AppShell(navigationShell: shell),
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/home',
                    builder: (_, _) => Center(
                      child: GestureDetector(
                        onTap: () => taps++,
                        child: const Text('tap target'),
                      ),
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
          size: const Size(1280, 900),
          overrides: [
            extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
          ],
        );
        host.router!.go('/home');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await settleIo(tester);

        // Open on desktop so covered becomes true.
        host.container.read(nowPlayingPanelProvider.notifier).open();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(host.container.read(nowPlayingPanelProvider).covered, isTrue);

        // Narrow to mobile (800), collapse the panel, then widen back to 1280.
        tester.view.physicalSize = const Size(800, 900);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(MobileNowPlaying), findsOneWidget);

        host.container.read(nowPlayingPanelProvider.notifier).openQueue();
        await settlePanel(tester);
        expect(panelState(tester).value, 2);
        tester.view.physicalSize = const Size(1280, 900);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(host.container.read(nowPlayingPanelProvider).queue, isTrue);
        tester.view.physicalSize = const Size(800, 900);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(panelState(tester).value, 2);
        await tester.binding.handlePopRoute();
        await settlePanel(tester);
        expect(panelState(tester).value, 1);
        panelState(tester).goTo(0);
        await tester.pump();
        await settlePanel(tester);
        expect(host.container.read(nowPlayingPanelProvider).open, isFalse);
        expect(host.container.read(nowPlayingPanelProvider).covered, isFalse);

        tester.view.physicalSize = const Size(1280, 900);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        await tester.tap(find.text('tap target'));
        await tester.pump();
        expect(taps, 1);
      },
    );
  });
}
