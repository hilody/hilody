import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'pill_harness.dart';

void main() {
  testWidgets('tuck() tucks a pill that never tucks by itself', (tester) async {
    final controller = KFloatingPillController();
    await pumpPill(tester, PillSetup()..controller = controller);
    controller.tuck();
    await tester.pumpAndSettle();
    expect(pillRect(tester).left, near(372));
    expect(pillOpacity(tester), 0.6);
  });

  testWidgets('wake() brings it back and counts the quiet time anew', (
    tester,
  ) async {
    final controller = KFloatingPillController();
    await pumpPill(
      tester,
      PillSetup()
        ..controller = controller
        ..hideAfter = const Duration(seconds: 3),
    );
    await waitSeconds(tester, 3);
    expect(pillRect(tester).width, near(56));
    controller.wake();
    await tester.pumpAndSettle();
    expect(pillRect(tester).left, near(228));
    await waitSeconds(tester, 2);
    expect(pillRect(tester).width, near(156));
    await waitSeconds(tester, 1);
    expect(pillRect(tester).width, near(56));
  });

  testWidgets('wake(animate: false) is in place after one frame', (
    tester,
  ) async {
    final controller = KFloatingPillController();
    await pumpPill(tester, PillSetup()..controller = controller);
    controller.tuck();
    // Also from the middle of the way there.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    controller.wake(animate: false);
    await tester.pump();
    expect(pillRect(tester), const Rect.fromLTWH(228, 400, 156, 56));
    await tester.pumpAndSettle();
    expect(pillRect(tester), const Rect.fromLTWH(228, 400, 156, 56));
  });

  testWidgets('neither command moves a pill under a finger', (tester) async {
    final controller = KFloatingPillController();
    await pumpPill(tester, PillSetup()..controller = controller);
    final gesture = await tester.startGesture(pillSpot(tester));
    controller.tuck();
    await tester.pumpAndSettle();
    expect(pillRect(tester).left, 228);
    expect(pillOpacity(tester), 1);
    await gesture.moveBy(const Offset(-100, 0));
    controller.wake(animate: false);
    await tester.pump();
    expect(pillRect(tester).left, 128);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('with no pill the commands do nothing', (tester) async {
    final controller = KFloatingPillController()
      ..tuck()
      ..wake(animate: false);
    await pumpPill(tester, PillSetup()..controller = controller);
    await tester.pumpWidget(const SizedBox());
    controller
      ..tuck()
      ..wake();
    expect(tester.takeException(), isNull);
  });
}
