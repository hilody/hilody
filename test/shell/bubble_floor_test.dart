import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/state/chat_view/composer_view.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/ai/ui/composer/chat_notice_card.dart';
import 'package:hilody/src/ai/ui/composer/composer.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ui/support/chat_ui_support.dart';
import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/bottom_bar_finders.dart';
import 'support/bubble_support.dart';

/// The gap the pill keeps over a floor.
const _gap = 8.0;

void main() {
  testWidgets('it stands on the dock, follows it down as it folds, and goes '
      'lower where there is no dock', (tester) async {
    final c = await pumpBubbleApp(tester, height: 640);
    final router = c.read(routerProvider)..go('/settings');
    await tester.pumpAndSettle();
    expect(find.byType(MiniPlayer), findsNothing);
    double dockTop() => tester.getTopLeft(bottomBar()).dy;
    final whole = pillBox(tester).bottom;
    expect(whole, lessThanOrEqualTo(dockTop() - _gap));

    await tester.dragFrom(const Offset(200, 300), const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(pillBox(tester).bottom, greaterThan(whole));

    router.push('/settings/about');
    await tester.pumpAndSettle();
    expect(find.byType(MobileDock), findsNothing);
    expect(pillBox(tester).bottom, 640 - _gap);
    router.pop();
    await tester.pumpAndSettle();
    expect(pillBox(tester).bottom, whole);
    await unmountApp(tester);
  });

  testWidgets('wide with no bar, the dock is empty without the card', (
    tester,
  ) async {
    await pumpBubbleApp(tester, width: 700);
    expect(find.byType(MobileDock), findsNothing);
    expect(pillBox(tester).bottom, 800 - _gap);
    await unmountApp(tester);
  });

  testWidgets('in the chat it stands on the composer and on a notice card', (
    tester,
  ) async {
    final c = await pumpBubbleApp(
      tester,
      overrides: [
        chatHostProvider.overrideWithValue(RecordingChatHost()),
        ...chatUiOverrides(session: FakeChatSession()),
      ],
    );
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    final composer = tester.getTopLeft(find.byType(Composer)).dy;
    expect(pillBox(tester).bottom, composer - _gap);

    c.read(composerSendNoticeProvider.notifier).set(const NoticeRemoved());
    await tester.pumpAndSettle();
    final card = tester.getTopLeft(find.byType(ChatNoticeCard)).dy;
    expect(card, lessThan(composer));
    expect(pillBox(tester).bottom, card - _gap);

    c.read(composerSendNoticeProvider.notifier).clear();
    await tester.pumpAndSettle();
    expect(pillBox(tester).bottom, composer - _gap);
    await unmountApp(tester);
  });
}
