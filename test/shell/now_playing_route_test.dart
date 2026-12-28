import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/current_track_cover.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'support/bubble_support.dart';
import 'support/now_playing_route_support.dart';

void main() {
  testWidgets('over the chat: queue, Back, Back returns to the chat with the '
      'draft and no keyboard; the pill comes back where it was', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'half a question');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final rest = pillBox(tester);
    // Typing again: the field has the focus when the pill is tapped.
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);

    await tapPill(tester);
    expect(routePage, findsOneWidget);
    expect(tester.getRect(routePage).top, 0);
    expect(c.read(nowPlayingPanelProvider).open, isFalse);
    expect(pillHidden(tester), isTrue);

    await openRouteQueue(tester);
    expect(find.byType(QueuePanel), findsOneWidget);
    await systemBack(tester);
    expect(find.byType(QueuePanel), findsNothing);
    expect(routePage, findsOneWidget);
    await systemBack(tester);
    expect(routePage, findsNothing);
    expect(topLocation(c), '/chat');
    expect(find.text('half a question'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(pillHidden(tester), isFalse);
    expect(pillBox(tester), rest);
    await unmountApp(tester);
  });

  testWidgets('a pull down and Esc close it; the pill is back each time', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester, hideAfter: 3);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    final rest = pillBox(tester);

    await tapPill(tester);
    // Half way and back: the page stays, nothing is left flying.
    final finger = await tester.startGesture(const Offset(200, 120));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, 30));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.getRect(routePage).top, greaterThan(50));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(routePage).top, 0);
    expect(find.byType(KSharedFlight), findsNothing);

    await tester.fling(
      find.byType(MobileNowPlaying),
      const Offset(0, 500),
      2000,
    );
    await tester.pumpAndSettle();
    expect(routePage, findsNothing);
    expect(pillHidden(tester), isFalse);
    expect(pillBox(tester), rest);

    await tapPill(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(routePage, findsNothing);
    expect(pillHidden(tester), isFalse);
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('the cover flies from the pill to the page and back, and not '
      'with reduced motion', (tester) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    final pill = pillBox(tester).deflate(4);
    final covers = find.descendant(
      of: find.byType(KSharedFlight),
      matching: find.byType(CurrentTrackCover),
    );

    await tester.tapAt(pill.center);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final early = tester.getRect(covers);
    // Out of the pill: still low and small.
    expect(early.center.dy, greaterThan(400));
    expect(early.width, inExclusiveRange(pill.width - 1, 250));
    await tester.pumpAndSettle();
    expect(covers, findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(covers, findsOneWidget);
    await tester.pumpAndSettle();
    expect(covers, findsNothing);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    await tester.tapAt(pill.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(covers, findsNothing);
    await tester.pumpAndSettle();
    expect(tester.getRect(routePage).top, 0);
    await unmountApp(tester);
  });

  testWidgets('the minimise button closes it, and the pill is back', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester, hideAfter: 3);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    final rest = pillBox(tester);
    await tapPill(tester);
    // The button of the landscape page.
    tester.view.physicalSize = const Size(800, 400);
    await tester.pumpAndSettle();
    await tester.tap(iconButton('Minimise'));
    await tester.pumpAndSettle();
    expect(routePage, findsNothing);
    expect(topLocation(c), '/chat');
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(pillBox(tester), rest);
    await unmountApp(tester);
  });

  testWidgets('two quick taps open one page', (tester) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    final at = pillBox(tester).centerLeft + const Offset(28, 0);
    await tester.tapAt(at);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(routePage, findsOneWidget);
    await systemBack(tester);
    expect(routePage, findsNothing);
    await unmountApp(tester);
  });

  testWidgets('from a chat opened from Now Playing the pill goes back to it, '
      'and never stacks two', (tester) async {
    final c = await pumpRouteApp(tester);
    final router = c.read(routerProvider);
    // Over the shell's panel.
    await tapPill(tester);
    expect(c.read(nowPlayingPanelProvider).open, isTrue);
    openChatPage(router);
    await tester.pumpAndSettle();
    await tapPill(tester);
    expect(routeStack(c), isNot(contains('/chat')));
    expect(c.read(nowPlayingPanelProvider).open, isTrue);
    expect(routePage, findsOneWidget);
    c.read(nowPlayingPanelProvider.notifier).close();
    await tester.pumpAndSettle();

    // Over the page of its own.
    openChatPage(router);
    await tester.pumpAndSettle();
    await tapPill(tester);
    router.push('/chat/history');
    await tester.pumpAndSettle();
    await tapPill(tester);
    expect(routePage, findsOneWidget);
    expect(topLocation(c), '/chat');
    await systemBack(tester);
    expect(routePage, findsNothing);
    await unmountApp(tester);
  });

  testWidgets('the end of the song closes it, also under an open menu', (
    tester,
  ) async {
    var playing = true;
    final c = await pumpRouteApp(tester, hasTrack: () => playing);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tapPill(tester);
    await tester.tap(routeMore);
    await tester.pumpAndSettle();
    playing = false;
    c.invalidate(hasCurrentTrackProvider);
    await tester.pumpAndSettle();
    expect(routePage, findsNothing);
    expect(find.text('Sleep timer'), findsNothing);
    expect(topLocation(c), '/chat');
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('turning the phone keeps it, a desktop window closes it', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester);
    // Not the chat: on a desktop its page goes, and would take this one along.
    await pushEdit(tester, c);
    await tapPill(tester);
    tester.view.physicalSize = const Size(800, 400);
    await tester.pumpAndSettle();
    expect(routePage, findsOneWidget);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(routePage, findsNothing);
    expect(c.read(nowPlayingPanelProvider).open, isFalse);
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });
}
