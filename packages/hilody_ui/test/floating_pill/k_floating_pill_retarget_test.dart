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
}
