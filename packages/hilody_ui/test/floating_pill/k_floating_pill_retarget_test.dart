import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'pill_harness.dart';

const _frame = Duration(milliseconds: 16);

void main() {
  testWidgets('follows a keyboard that rises frame by frame', (tester) async {
    await pumpPill(tester, PillSetup()..height = heightAt(700));
    var last = pillRect(tester).top;
    for (var i = 1; i <= 15; i++) {
      tester.view.viewInsets = FakeViewPadding(bottom: 20.0 * i);
      await tester.pump(_frame);
      final top = pillRect(tester).top;
      // The first frames only start the spring.
      if (i > 5) expect(top, lessThan(last - 1), reason: 'frame $i');
      last = top;
    }
    await tester.pumpAndSettle();
    expect(pillRect(tester).bottom, near(492));
  });

  testWidgets('a throw keeps its speed when the place changes a little', (
    tester,
  ) async {
    for (final change in [1e-9, 2.0]) {
      final setup = PillSetup();
      await pumpPill(tester, setup);
      final gesture = await tester.startGesture(pillSpot(tester));
      var at = Duration.zero;
      for (var i = 0; i < 4; i++) {
        at += _frame;
        await gesture.moveBy(const Offset(-30, 0), timeStamp: at);
      }
      await gesture.up(timeStamp: at);
      for (var i = 0; i < 3; i++) {
        await tester.pump(_frame);
      }
      final before = pillRect(tester).left;
      await tester.pump(_frame);
      final step = before - pillRect(tester).left;
      expect(step, greaterThan(5));
      await pumpPill(tester, setup..height = heightAt(400 + change));
      final changed = pillRect(tester).left;
      await tester.pump(_frame);
      expect(changed - pillRect(tester).left, greaterThan(step / 2));
      await tester.pumpAndSettle();
      expect(pillRect(tester).left, near(16));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a floor that changes under a resting finger does not pull the '
      'pill away', (tester) async {
    final floor = ValueNotifier<double?>(null);
    final setup = PillSetup()
      ..height = heightAt(700)
      ..floor = floor;
    final log = await pumpPill(tester, setup);
    final gesture = await tester.startGesture(pillSpot(tester));
    floor.value = 600;
    await pumpPill(tester, setup, log);
    await tester.pump(_frame);
    for (var i = 0; i < 5; i++) {
      await gesture.moveBy(const Offset(-20, -40));
      await tester.pump(_frame);
    }
    expect(pillRect(tester).topLeft, const Offset(128, 500));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a floor moves the pill again after a hold on the cover', (
    tester,
  ) async {
    final floor = ValueNotifier<double?>(null);
    final log = await pumpPill(
      tester,
      PillSetup()
        ..height = heightAt(700)
        ..floor = floor,
    );
    final gesture = await tester.startGesture(pillSpot(tester));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log.events, ['hold']);
    floor.value = 600;
    await tester.pumpAndSettle();
    expect(pillRect(tester).top, near(536));
  });

  testWidgets('tucks at the edge of the safe area, on either side', (
    tester,
  ) async {
    const bar = EdgeInsets.symmetric(horizontal: 48);
    for (final (side, towards, tucked) in [
      (KPillSide.right, 1.0, 324.0),
      (KPillSide.left, -1.0, 20.0),
    ]) {
      await pumpPill(
        tester,
        PillSetup()
          ..side = side
          ..media = (m) => m.copyWith(viewPadding: bar),
      );
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(pillSpot(tester));
      await gesture.moveBy(Offset(300 * towards, 0));
      await tester.pump();
      // The finger goes no further than where the tucked pill rests.
      expect(
        side == KPillSide.right
            ? pillRect(tester).left
            : pillRect(tester).right - 56,
        tucked,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(pillRect(tester).left, near(tucked));
      expect(pillRect(tester).width, near(56));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a pill never placed is only pushed by a floor', (tester) async {
    final floor = ValueNotifier<double?>(null);
    final setup = PillSetup()
      ..height = null
      ..floor = floor;
    await pumpPill(tester, setup);
    final top = pillRect(tester).top;
    expect(top, near(8 + 728 * 0.72));
    floor.value = 700; // still room down to 636
    await tester.pumpAndSettle();
    expect(pillRect(tester).top, near(top));
    floor.value = 400;
    await tester.pumpAndSettle();
    expect(pillRect(tester).top, near(336));
    floor.value = null;
    await tester.pumpAndSettle();
    expect(pillRect(tester).top, near(top));
  });

  testWidgets('the height is a share of the screen, kept when it turns', (
    tester,
  ) async {
    final setup = PillSetup()..height = 0.5;
    await pumpPill(tester, setup);
    expect(pillRect(tester).top, near(372));
    tester.view.physicalSize = const Size(800, 400);
    await tester.pumpAndSettle();
    expect(pillRect(tester).top, near(172));
  });

  testWidgets('given back what it reported, the pill does not move', (
    tester,
  ) async {
    final setup = PillSetup();
    final log = await pumpPill(tester, setup);
    await placePill(tester, pillSpot(tester), const Offset(0, -137));
    final rect = pillRect(tester);
    expect(log.placed!.$2, inInclusiveRange(0, 1));
    await pumpPill(tester, setup..height = log.placed!.$2, log);
    expect(tester.hasRunningAnimations, false);
    expect(pillRect(tester), rect);
  });

  testWidgets('an arrow to the side keeps the height a floor is hiding', (
    tester,
  ) async {
    final floor = ValueNotifier<double?>(400);
    final setup = PillSetup()
      ..height = heightAt(700)
      ..floor = floor;
    final log = await pumpPill(tester, setup);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expectPlaced(log, KPillSide.left, 700);
    floor.value = null;
    await tester.pumpAndSettle();
    expect(pillRect(tester).top, near(700));
  });

  testWidgets('an arrow with Alt, Ctrl or Meta is left to the app', (
    tester,
  ) async {
    final log = await pumpPill(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    for (final modifier in [
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.metaLeft,
    ]) {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(modifier);
    }
    expect(log.placed, isNull);
  });
}
