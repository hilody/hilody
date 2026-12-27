import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'pill_harness.dart';

void main() {
  testWidgets('rests at the remembered edge, 56 high and as wide as its '
      'buttons', (tester) async {
    await pumpPill(tester);
    expect(pillRect(tester), const Rect.fromLTWH(228, 400, 156, 56));
    await pumpPill(tester, PillSetup()..side = KPillSide.left);
    await tester.pumpAndSettle();
    expect(pillRect(tester).left, near(16));
  });

  testWidgets('stays under the finger, the first 8 dp included', (
    tester,
  ) async {
    await pumpPill(tester);
    final gesture = await tester.startGesture(pillSpot(tester));
    await gesture.moveBy(const Offset(-7, 0));
    await tester.pump();
    expect(pillRect(tester).left, 228);
    await gesture.moveBy(const Offset(-3, 0));
    await tester.pump();
    expect(pillRect(tester).left, 218);
    await gesture.moveBy(const Offset(-20, -40));
    await tester.pump();
    expect(pillRect(tester).topLeft, const Offset(198, 360));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a throw from mid screen reaches the other edge and does not '
      'tuck', (tester) async {
    final log = await pumpPill(tester);
    await dragPill(tester, pillSpot(tester), const Offset(-200, 0));
    expect(pillRect(tester).left, near(16));
    expect(pillRect(tester).width, 156);
    expect(log.placed, (KPillSide.left, 400.0));
  });

  testWidgets('a flick at its own edge tucks it, on either side', (
    tester,
  ) async {
    final log = await pumpPill(tester);
    await dragPill(tester, pillSpot(tester), const Offset(20, 0), steps: 2);
    expect(pillRect(tester).left, near(372));
    expect(pillRect(tester).width, near(56));
    expect(log.placed?.$1, KPillSide.right);

    await pumpPill(tester, PillSetup()..side = KPillSide.left, log);
    await tester.tapAt(const Offset(390, 428)); // wakes it, on the left now
    await tester.pumpAndSettle();
    expect(pillRect(tester).left, near(16));
    await dragPill(tester, pillSpot(tester), const Offset(-20, 0), steps: 2);
    expect(pillRect(tester).left, near(-28));
  });

  testWidgets('a slow 20 dp push comes back, one of 30 tucks', (tester) async {
    await pumpPill(tester);
    await placePill(tester, pillSpot(tester), const Offset(20, 0));
    expect(
      pillRect(tester),
      rectMoreOrLessEquals(
        const Rect.fromLTWH(228, 400, 156, 56),
        epsilon: 0.5,
      ),
    );
    await placePill(tester, pillSpot(tester), const Offset(30, 0));
    expect(pillRect(tester).left, near(372));
  });

  testWidgets('tucked and dragged along the edge, it moves and stays tucked', (
    tester,
  ) async {
    final log = await pumpPill(tester);
    await placePill(tester, pillSpot(tester), const Offset(30, 0));
    await placePill(tester, const Offset(385, 428), const Offset(0, -200));
    expect(pillRect(tester).left, near(372));
    expect(pillRect(tester).top, near(200));
    expect(pillRect(tester).width, near(56));
    expect(log.placed, (KPillSide.right, 200.0));
  });

  testWidgets('tucked: faint, 48 of it can be tapped, a tap only brings it '
      'back', (tester) async {
    final log = await pumpPill(tester);
    await placePill(tester, pillSpot(tester), const Offset(30, 0));
    expect(pillOpacity(tester), 0.6);
    expect(find.semantics.byLabel('Show'), findsOne);
    expect(find.semantics.byLabel('b0'), findsNothing);
    // 353 is 19 left of the drawn half, inside the 48 dp of touch.
    await tester.tapAt(const Offset(353, 428));
    await tester.pumpAndSettle();
    expect(log.events, isEmpty);
    expect(pillRect(tester).left, near(228));
    expect(pillOpacity(tester), 1);
  });

  testWidgets('tucks by itself after the quiet time, counted anew after a '
      'touch', (tester) async {
    await pumpPill(tester, PillSetup()..hideAfter = const Duration(seconds: 3));
    await waitSeconds(tester, 2);
    await tester.tapAt(pillSpot(tester, 0));
    await waitSeconds(tester, 2);
    expect(pillRect(tester).left, near(228));
    await waitSeconds(tester, 1);
    expect(pillRect(tester).left, near(372));
  });

  testWidgets('does not tuck while a finger is on it', (tester) async {
    await pumpPill(tester, PillSetup()..hideAfter = const Duration(seconds: 3));
    final gesture = await tester.startGesture(pillSpot(tester, 0));
    await waitSeconds(tester, 10);
    expect(pillRect(tester).width, 156);
    await gesture.up();
    await waitSeconds(tester, 3);
    expect(pillRect(tester).width, near(56));
  });

  testWidgets('does not tuck under a screen reader or keyboard focus', (
    tester,
  ) async {
    await pumpPill(
      tester,
      PillSetup()
        ..hideAfter = const Duration(seconds: 3)
        ..media = (m) => m.copyWith(accessibleNavigation: true),
    );
    await waitSeconds(tester, 10);
    expect(pillRect(tester).width, 156);

    await pumpPill(tester, PillSetup()..hideAfter = const Duration(seconds: 3));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await waitSeconds(tester, 10);
    expect(pillRect(tester).width, 156);
  });

  testWidgets('a hold on the cover calls the hold, and the lift is no tap', (
    tester,
  ) async {
    final log = await pumpPill(tester);
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    final gesture = await tester.startGesture(pillSpot(tester));
    await gesture.moveBy(const Offset(5, 0));
    await tester.pump(const Duration(milliseconds: 500));
    expect(log.events, ['hold']);
    expect(haptics, ['HapticFeedbackType.selectionClick']);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log.events, ['hold']);
    await tester.tapAt(pillSpot(tester));
    expect(log.events, ['hold', 'tap']);
  });

  testWidgets('a button fires for a tap and never for a drag that started on '
      'it', (tester) async {
    final log = await pumpPill(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tapAt(pillSpot(tester, i));
      await tester.pumpAndSettle();
      expect(log.events, ['b$i']);
      log.events.clear();
      // Past the drag slop, short of the button's own tap slop.
      final before = pillRect(tester).top;
      await placePill(tester, pillSpot(tester, i), const Offset(0, -12));
      expect(log.events, isEmpty);
      expect(pillRect(tester).top, near(before - 12));
    }
  });

  testWidgets('a second finger does nothing', (tester) async {
    final log = await pumpPill(tester);
    final first = await tester.startGesture(pillSpot(tester), pointer: 1);
    final second = await tester.startGesture(pillSpot(tester, 0), pointer: 2);
    await second.up();
    await first.moveBy(const Offset(0, -100));
    await first.up();
    await tester.pumpAndSettle();
    expect(log.events, isEmpty);
    expect(pillRect(tester).top, near(300));
  });

  testWidgets('a cancelled drag goes back', (tester) async {
    final log = await pumpPill(tester);
    final gesture = await tester.startGesture(pillSpot(tester));
    await gesture.moveBy(const Offset(-100, -100));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(pillRect(tester).topLeft.dx, near(228));
    expect(pillRect(tester).topLeft.dy, near(400));
    expect(log.placed, isNull);
  });

  testWidgets('can be caught while it slides', (tester) async {
    await pumpPill(tester);
    final gesture = await tester.startGesture(pillSpot(tester));
    await gesture.moveBy(const Offset(-200, 0));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 60));
    final caught = pillRect(tester).topLeft;
    expect(caught.dx, greaterThan(16));
    final again = await tester.startGesture(pillSpot(tester));
    await tester.pump(const Duration(milliseconds: 200));
    expect(pillRect(tester).topLeft, caught);
    await again.up();
    await tester.pumpAndSettle();
  });

  testWidgets('leaves a drag from the system gesture edge alone, not a tap', (
    tester,
  ) async {
    final log = await pumpPill(
      tester,
      PillSetup()
        ..media = (m) => m.copyWith(
          systemGestureInsets: const EdgeInsets.symmetric(horizontal: 30),
        ),
    );
    await placePill(tester, const Offset(380, 428), const Offset(-100, -100));
    expect(pillRect(tester).topLeft, const Offset(228, 400));
    await tester.tapAt(const Offset(372, 428));
    await tester.pumpAndSettle();
    expect(log.events, ['b1']);
  });

  testWidgets('arrows move it and Shift+F10 is the hold', (tester) async {
    final log = await pumpPill(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(pillRect(tester).left, near(16));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(log.placed, (KPillSide.left, 432.0));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(log.placed, (KPillSide.right, 400.0));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(log.events, ['hold', 'tap']);
  });

  testWidgets('is read as a group with a named cover and its second action', (
    tester,
  ) async {
    await pumpPill(tester);
    expect(find.semantics.byLabel('Player'), findsOne);
    final cover = tester.getSemantics(find.bySemanticsLabel('Open'));
    final ids = cover.getSemanticsData().customSemanticsActionIds!;
    expect(ids.map((id) => CustomSemanticsAction.getAction(id)!.label), [
      'Change style',
    ]);
  });

  testWidgets('grows towards the middle, its outer edge still', (tester) async {
    for (final side in KPillSide.values) {
      final setup = PillSetup()..side = side;
      final log = await pumpPill(tester, setup);
      await tester.pumpAndSettle();
      double outer() => side == KPillSide.left
          ? pillRect(tester).left
          : pillRect(tester).right;
      final before = outer();
      await pumpPill(tester, setup..actions = 4, log);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 50));
      expect(pillRect(tester).width, inExclusiveRange(156, 252));
      expect(outer(), near(before));
      await tester.pumpAndSettle();
      expect(pillRect(tester).width, near(252));
    }
  });

  testWidgets('with animations off it is there at once', (tester) async {
    await pumpPill(
      tester,
      PillSetup()..media = (m) => m.copyWith(disableAnimations: true),
    );
    final gesture = await tester.startGesture(pillSpot(tester));
    await gesture.moveBy(const Offset(-200, 0));
    await gesture.up();
    await tester.pump();
    expect(pillRect(tester).left, 16);
    expect(tester.hasRunningAnimations, false);
  });

  testWidgets('hidden, it is laid out but out of reach', (tester) async {
    final setup = PillSetup()..hideAfter = const Duration(seconds: 3);
    final log = await pumpPill(tester, setup);
    await pumpPill(tester, setup..hidden = true, log);
    await waitSeconds(tester, 10);
    expect(pillRect(tester), const Rect.fromLTWH(228, 400, 156, 56));
    expect(pillOpacity(tester), 0);
    expect(find.semantics.byLabel('Open'), findsNothing);
    await tester.tapAt(const Offset(256, 428));
    await tester.tapAt(const Offset(308, 428));
    expect(log.events, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(log.events, isEmpty);
  });

  testWidgets('hidden in mid drag, it drops the drag and goes back', (
    tester,
  ) async {
    final setup = PillSetup();
    final log = await pumpPill(tester, setup);
    final gesture = await tester.startGesture(pillSpot(tester));
    await gesture.moveBy(const Offset(-100, -100));
    await pumpPill(tester, setup..hidden = true, log);
    await gesture.moveBy(const Offset(-50, -50));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(pillRect(tester).topLeft.dx, near(228));
    expect(pillRect(tester).topLeft.dy, near(400));
    expect(log.placed, isNull);
  });

  testWidgets('a touch on it does not take the focus from a text field', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await pumpPill(
      tester,
      null,
      null,
      Align(
        alignment: Alignment.topCenter,
        child: Material(
          child: TextField(
            focusNode: focus,
            autofocus: true,
            onTapOutside: (_) => focus.unfocus(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(focus.hasFocus, true);
    await tester.tapAt(pillSpot(tester));
    await placePill(tester, pillSpot(tester, 0), const Offset(0, -40));
    expect(focus.hasFocus, true);
  });

  testWidgets('holds its size with 200 % text, light and dark', (tester) async {
    for (final brightness in Brightness.values) {
      await pumpPill(
        tester,
        PillSetup()
          ..brightness = brightness
          ..actions = 4
          ..media = (m) => m.copyWith(textScaler: const TextScaler.linear(2)),
      );
      await tester.pumpAndSettle();
      expect(pillRect(tester).size, const Size(252, 56));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a drag builds neither the cover nor the buttons again', (
    tester,
  ) async {
    final log = await pumpPill(tester);
    final before = (log.coverBuilds, log.actionBuilds);
    await dragPill(
      tester,
      pillSpot(tester),
      const Offset(-200, -100),
      steps: 10,
    );
    expect((log.coverBuilds, log.actionBuilds), before);
  });
}
