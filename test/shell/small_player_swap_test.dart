import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/small_player_providers.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/transport_buttons.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';

import '../ai/ui/support/chat_ui_support.dart';
import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/memory_settings_store.dart';
import 'support/bubble_support.dart';

/// Holds the pill's cover.
Future<void> _hold(WidgetTester tester) async {
  await tester.longPressAt(pillBox(tester).centerLeft + const Offset(28, 0));
  await tester.pumpAndSettle();
}

/// Which skip buttons the pill shows.
String _skips() => [
  if (find
      .descendant(of: bubblePlayer, matching: find.byType(PreviousButton))
      .evaluate()
      .isNotEmpty)
    'p',
  if (find
      .descendant(of: bubblePlayer, matching: find.byType(NextButton))
      .evaluate()
      .isNotEmpty)
    'n',
].join();

void main() {
  for (final (name, width) in [('a phone', 400.0), ('wide, no dock', 700.0)]) {
    testWidgets('where the card can show, holds walk next, both, the card '
        '($name)', (tester) async {
      final c = await pumpBubbleApp(tester, width: width);
      expect(_skips(), '');
      await _hold(tester);
      expect(_skips(), 'n');
      await _hold(tester);
      expect(_skips(), 'pn');
      await _hold(tester);
      expect(bubblePlayer, findsNothing);
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(c.read(bubbleButtonsProvider), BubbleButtons.none);
      expect(c.read(smallPlayerProvider), SmallPlayer.card);
      await unmountApp(tester);
    });
  }

  testWidgets('the hold that brings the card leaves nothing of the pill '
      'behind to tuck', (tester) async {
    final store = MemorySettingsStore();
    await store.write('appearance.bubble_buttons', 'both');
    await pumpBubbleApp(tester, settings: store, hideAfter: 3);
    await _hold(tester);
    expect(bubblePlayer, findsNothing);
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('with the keyboard up the holds go round without the card', (
    tester,
  ) async {
    final c = await pumpBubbleApp(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    for (final shown in ['n', 'pn', '']) {
      await _hold(tester);
      expect(_skips(), shown);
    }
    expect(c.read(smallPlayerProvider), SmallPlayer.bubble);
    await unmountApp(tester);
  });

  testWidgets('in the chat and on a Settings page the holds go round without '
      'the card', (tester) async {
    final c = await pumpBubbleApp(
      tester,
      overrides: [chatHostProvider.overrideWithValue(RecordingChatHost())],
    );
    final router = c.read(routerProvider);
    for (final go in [
      () => openChatPage(router),
      () => router.push('/settings/about'),
    ]) {
      go();
      await tester.pumpAndSettle();
      for (final shown in ['n', 'pn', '']) {
        await _hold(tester);
        expect(_skips(), shown);
      }
      expect(c.read(smallPlayerProvider), SmallPlayer.bubble);
      router.go('/');
      await tester.pumpAndSettle();
    }
    await unmountApp(tester);
  });
}
