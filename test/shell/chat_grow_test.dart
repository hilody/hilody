import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/ai_extension.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/shell/state/chat_place.dart';
import 'package:hilody/src/shell/ui/minimised_fan.dart';
import 'package:hilody/src/shell/ui/minimised_look.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ui/support/chat_ui_support.dart';
import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/app_harness.dart';
import '../support/icon_button_finders.dart';
import 'support/minimised_support.dart';
import 'support/now_playing_route_support.dart';
import 'support/wide_dock_support.dart';

final _page = find.byType(ChatPageMobile);

/// The ✦ of a page's header.
final _star = find
    .byWidgetPredicate((w) => w is KIconButton && w.icon == KIcons.ai)
    .hitTestable();

Finder get _clips => find.ancestor(of: _page, matching: find.byType(ClipRRect));

/// What is cut out of the screen for the chat: the outermost clip around it.
Rect _frame(WidgetTester tester) => tester.getRect(_clips.last);

Size _window(WidgetTester tester) =>
    tester.view.physicalSize / tester.view.devicePixelRatio;

/// Draws until the chat page is there, without letting time pass.
Future<Rect> _firstFrame(WidgetTester tester) async {
  for (var frame = 0; frame < 10 && _page.evaluate().isEmpty; frame++) {
    await tester.pump();
  }
  return _frame(tester);
}

Future<void> _grows(WidgetTester tester, Rect button) async {
  final first = await _firstFrame(tester);
  expect(first.left, closeTo(button.left, 1.1));
  expect(first.top, closeTo(button.top, 1.1));
  expect(first.right, closeTo(button.right, 1.1));
  expect(first.bottom, closeTo(button.bottom, 1.1));
  final mark = find.descendant(
    of: _clips.last,
    matching: find.byType(ChatMark),
  );
  expect(
    (tester.getCenter(mark) - button.center).distance,
    lessThanOrEqualTo(1.6),
  );
  await settleFrames(tester);
  expect(_frame(tester), Offset.zero & _window(tester));
}

/// The page is as wide as the window on every frame, and comes from below. The
/// clip around it is the slide's; the outer one is the frame's, at rest.
Future<void> _slides(WidgetTester tester) async {
  await _firstFrame(tester);
  var below = false;
  for (var frame = 0; frame < 80; frame++) {
    final rect = tester.getRect(_clips.first);
    expect(rect.width, _window(tester).width);
    below |= rect.top > 100;
    await tester.pump(minimisedFrame);
  }
  expect(below, isTrue);
}

/// The chat waiting in the button, in the whole app.
Future<MinimisedRig> _waiting(
  WidgetTester tester, {
  SmallPlayer style = SmallPlayer.card,
}) async {
  final rig = await MinimisedRig.pump(tester, style, 400);
  await rig.minimiseChat();
  return rig;
}

void main() {
  for (final style in SmallPlayer.values) {
    testWidgets('${style.name}: opened by the button, the chat grows out of '
        'it, and ⌄ shrinks into it', (tester) async {
      final rig = await _waiting(tester, style: style);
      final button = tester.getRect(buttonSlot);
      await tester.tap(hitButton);
      await _grows(tester, button);

      await tester.tap(byIconButton('Minimise'));
      await tester.pump();
      var last = _frame(tester);
      expect(last, Offset.zero & _window(tester));
      for (var frame = 0; frame < 100 && _page.evaluate().isNotEmpty; frame++) {
        last = _frame(tester);
        await tester.pump(minimisedFrame);
      }
      expect(last, rectMoreOrLessEquals(button, epsilon: 1.1));
      await settleFrames(tester);
      expect(_page, findsNothing);
      expect(buttonPainted(tester), isTrue);
      await rig.end();
    });
  }

  testWidgets('opened by its icon in the fan, it grows out of the button', (
    tester,
  ) async {
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    await rig.openMinimised();
    await rig.minimiseChat();
    final button = tester.getRect(buttonSlot);
    await tester.tap(hitButton);
    await settleFrames(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(MinimisedFan),
        matching: find.text('AI chat'),
      ),
    );
    await _grows(tester, button);
    await rig.end();
  });

  testWidgets('opened by its card, it grows out of the button', (tester) async {
    final rig = await _waiting(tester);
    final button = tester.getRect(buttonSlot);
    await tester.longPress(hitButton);
    await settleFrames(tester);
    await tester.tap(find.textContaining('AI chat').hitTestable());
    await _grows(tester, button);
    await rig.end();
  });

  testWidgets('✦ slides it up, also while it waits in the button', (
    tester,
  ) async {
    final rig = await _waiting(tester);
    await tester.tap(_star.first);
    await _slides(tester);
    await rig.end();
  });

  testWidgets('Back from the AI settings slides a chat that had grown', (
    tester,
  ) async {
    final rig = await _waiting(tester);
    await tester.tap(hitButton);
    await settleFrames(tester);
    await tester.tap(byIconButton('Chat options'));
    await settleFrames(tester);
    await tester.tap(find.text('AI settings'));
    await settleFrames(tester);
    expect(_page, findsNothing);
    await tester.binding.handlePopRoute();
    await _slides(tester);
    await rig.end();
  });

  testWidgets('Ask AI slides it up', (tester) async {
    await pumpRouteApp(
      tester,
      overrides: [
        askAiEntryOverride,
        queueViewProvider.overrideWith(
          (ref) => Stream.value(
            const QueueView(
              items: [QueueItem(entryId: 1, trackId: TrackId(1), sortKey: 'a')],
              current: 0,
            ),
          ),
        ),
      ],
    );
    await tapPill(tester);
    await tester.tap(routeMore);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ask AI'));
    await _slides(tester);
    await unmountApp(tester);
  });

  testWidgets('while the dock comes back from a fold, it grows out of where '
      'the button comes to rest', (tester) async {
    final c = await pumpHilodyApp(
      tester,
      width: 400,
      extensions: const [StatefulNav(), AiExtension()],
      overrides: [
        ...chatUiOverrides(session: FakeChatSession()),
        chatHostOverride,
        hasCurrentTrackProvider.overrideWith((ref) => true),
      ],
    );
    c
        .read(composerDraftProvider.notifier)
        .set(const TextEditingValue(text: 'hello'));
    c.read(chatPlaceProvider.notifier).leaveBehind();
    await tester.pumpAndSettle();
    final rest = tester.getRect(buttonSlot);
    await tester.dragFrom(const Offset(200, 300), const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(200, 300), const Offset(0, 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final fold = tester
        .element(find.byType(MobileDock))
        .getInheritedWidgetOfExactType<KDockFold>()!;
    expect(fold.progress.value, inExclusiveRange(0.1, 0.5));
    await tester.tap(hitButton);
    await _grows(tester, rest);
    await unmountApp(tester);
  });

  testWidgets('in landscape it grows out of the button too', (tester) async {
    final rig = await _waiting(tester);
    setView(tester, const Size(800, 400));
    await settleFrames(tester);
    final button = tester.getRect(buttonSlot);
    await tester.tap(hitButton);
    await _grows(tester, button);
    await rig.end();
  });
}
