import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/small_player_providers.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ui/support/chat_ui_support.dart';
import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../shell/support/bubble_support.dart';

void main() {
  testWidgets('it stays where it is across tabs, Settings pages, the chat and '
      'the keyboard', (tester) async {
    final c = await pumpBubbleApp(
      tester,
      place: 0.5,
      overrides: [chatHostProvider.overrideWithValue(RecordingChatHost())],
    );
    final router = c.read(routerProvider);
    final rest = pillBox(tester);
    for (final go in [
      () => router.go('/library'),
      () => router.go('/settings'),
      () => router.push('/settings/about'),
      () => openChatPage(router),
    ]) {
      go();
      await tester.pumpAndSettle();
      expect(pillHidden(tester), isFalse);
      expect(pillBox(tester), rest);
    }
    tester.view.viewInsets = const FakeViewPadding(bottom: 500);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(pillBox(tester).bottom, lessThanOrEqualTo(300));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(pillBox(tester), rest);
    await unmountApp(tester);
  });

  testWidgets('changing the style and hiding the pill leave the router alone: '
      'the page keeps its scroll', (tester) async {
    final c = await pumpBubbleApp(tester, height: 500);
    final router = c.read(routerProvider)..go('/settings');
    await tester.pumpAndSettle();
    final scrolled = find.byType(Scrollable).first;
    await tester.drag(scrolled, const Offset(0, -150));
    await tester.pumpAndSettle();
    final navigator = router.routerDelegate.navigatorKey.currentState;
    final position = tester.state<ScrollableState>(scrolled).position;
    final at = position.pixels;
    expect(at, greaterThan(0));

    Future<void> check(Future<void> Function() change) async {
      await change();
      await tester.pumpAndSettle();
      expect(router.routerDelegate.navigatorKey.currentState, same(navigator));
      expect(tester.state<ScrollableState>(scrolled).position, same(position));
      expect(position.pixels, at);
    }

    final style = c.read(smallPlayerProvider.notifier);
    await check(() => style.set(SmallPlayer.card));
    expect(bubblePlayer, findsNothing);
    expect(find.byType(MiniPlayer), findsOneWidget);
    await check(() => style.set(SmallPlayer.bubble));
    expect(bubblePlayer, findsOneWidget);
    expect(find.byType(MiniPlayer), findsNothing);

    final context = router.routerDelegate.navigatorKey.currentContext!;
    await check(() async {
      showDialog<void>(context: context, builder: (_) => const Text('d'));
    });
    expect(pillHidden(tester), isTrue);
    await check(() async => router.pop());
    expect(pillHidden(tester), isFalse);
    await unmountApp(tester);
  });

  testWidgets('no song, no pill, even when the song ends under a drag', (
    tester,
  ) async {
    var playing = true;
    final c = await pumpBubbleApp(
      tester,
      hideAfter: 3,
      hasTrack: () => playing,
    );
    final finger = await tester.startGesture(pillBox(tester).center);
    await finger.moveBy(const Offset(-60, -60));
    await tester.pump();
    playing = false;
    c.invalidate(hasCurrentTrackProvider);
    await tester.pumpAndSettle();
    expect(bubblePlayer, findsNothing);
    await finger.up();
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
    playing = true;
    c.invalidate(hasCurrentTrackProvider);
    await tester.pumpAndSettle();
    expect(bubblePlayer, findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('it shows in a chat opened from Now Playing and hides again '
      'on the way back', (tester) async {
    final c = await pumpBubbleApp(
      tester,
      overrides: [chatHostProvider.overrideWithValue(RecordingChatHost())],
    );
    final router = c.read(routerProvider);
    c.read(nowPlayingPanelProvider.notifier).open();
    await tester.pumpAndSettle();
    expect(pillHidden(tester), isTrue);
    openChatPage(router);
    await tester.pumpAndSettle();
    expect(pillHidden(tester), isFalse);
    router.pop();
    await tester.pumpAndSettle();
    expect(pillHidden(tester), isTrue);
    await unmountApp(tester);
  });

  testWidgets('gone on the desktop width, back when narrow again', (
    tester,
  ) async {
    await pumpBubbleApp(tester);
    expect(bubblePlayer, findsOneWidget);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(bubblePlayer, findsNothing);
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(bubblePlayer, findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('a held ✕ shows its tooltip; a tap on the cover opens Now '
      'Playing, which hides the pill', (tester) async {
    final c = await pumpBubbleApp(tester);
    await tester.longPress(find.byIcon(KIcons.close));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Stop playback'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 3));

    await tester.tapAt(pillBox(tester).centerLeft + const Offset(28, 0));
    await tester.pumpAndSettle();
    expect(c.read(nowPlayingPanelProvider).open, isTrue);
    expect(pillHidden(tester), isTrue);
    c.read(nowPlayingPanelProvider.notifier).close();
    await tester.pumpAndSettle();
    expect(pillHidden(tester), isFalse);
    await unmountApp(tester);
  });
}
