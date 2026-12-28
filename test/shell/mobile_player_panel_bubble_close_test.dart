import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/small_player_providers.dart';
import 'package:hilody/src/playback/ui/bubble_preview.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'support/now_playing_route_support.dart';
import 'support/panel_bubble_support.dart';

/// Where Now Playing closes to when the pill moved or tucked under it.
void main() {
  testWidgets('back from the chat, it closes onto the pill over the dock, '
      'not over the composer', (tester) async {
    final c = await pumpRouteApp(tester);
    final pill = tester.getRect(pillBlock);
    await tapCover(tester);
    await tester.pumpAndSettle();
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    expect(tester.getRect(pillBlock).top, isNot(pill.top));
    await systemBack(tester);

    expect(await closeWithBack(tester), nearRect(pill));
    expect(tester.getRect(pillBlock), pill);
    await unmountApp(tester);
  });

  testWidgets('on a page with no dock, back from the chat, it closes onto the '
      'pill at the bottom', (tester) async {
    final c = await pumpRouteApp(tester);
    c.read(routerProvider).go('/settings/appearance');
    await tester.pumpAndSettle();
    expect(find.byType(MobileDock), findsNothing);
    final pill = tester.getRect(pillBlock);
    await tapCover(tester);
    await tester.pumpAndSettle();
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    expect(tester.getRect(pillBlock).top, lessThan(pill.top));
    await systemBack(tester);
    expect(find.byType(MobileNowPlaying), findsOneWidget);

    expect(await closeWithBack(tester), nearRect(pill));
    expect(tester.getRect(pillBlock), pill);
    await unmountApp(tester);
  });

  for (final (side, reduced) in [
    (BubbleSide.right, false),
    (BubbleSide.left, false),
    (BubbleSide.right, true),
  ]) {
    testWidgets('a pill that tucked over the chat is out again when Now '
        'Playing closes onto it, ${side.name} edge'
        '${reduced ? ', reduced motion' : ''}', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: reduced);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final c = await pumpRouteApp(tester, hideAfter: 2);
      c.read(bubblePlaceProvider.notifier).set(BubblePlace(side, 1));
      await tester.pumpAndSettle();
      final pill = tester.getRect(pillBlock);

      await tapCover(tester);
      await tester.pumpAndSettle();
      openChatPage(c.read(routerProvider));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(c.read(bubblePillProvider).tucked, isTrue);
      await systemBack(tester);
      expect(find.byType(MobileNowPlaying), findsOneWidget);

      if (reduced) {
        await systemBack(tester);
      } else {
        expect(await closeWithBack(tester), nearRect(pill));
      }
      expect(c.read(bubblePillProvider).tucked, isFalse);
      expect(tester.getRect(pillBlock), pill);
      await unmountApp(tester);
    });
  }
}
