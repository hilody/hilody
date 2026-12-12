import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late int steps;
  late int ends;
  late int taps;

  Future<void> pump(
    WidgetTester tester, {
    bool enabled = true,
    Widget? around,
  }) async {
    Widget body = Center(
      child: KHoldRepeat(
        enabled: enabled,
        onStep: () => steps++,
        onEnd: () => ends++,
        child: KIconButton(
          icon: Icons.add,
          tooltip: 'More',
          onPressed: () => taps++,
        ),
      ),
    );
    if (around != null) body = around;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: body)));
  }

  Offset center(WidgetTester tester) =>
      tester.getCenter(find.byType(KHoldRepeat));

  setUp(() {
    steps = 0;
    ends = 0;
    taps = 0;
  });

  testWidgets('a tap is the button\'s own press: no repeat step', (
    tester,
  ) async {
    await pump(tester);
    await tester.tapAt(center(tester));
    await tester.pump(const Duration(seconds: 1));
    expect([taps, steps, ends], [1, 0, 0]);
  });

  testWidgets('held: first step at 400 ms, then every 100 ms, end once', (
    tester,
  ) async {
    await pump(tester);
    final g = await tester.startGesture(center(tester));
    await tester.pump(const Duration(milliseconds: 399));
    expect(steps, 0);
    await tester.pump(const Duration(milliseconds: 2));
    expect(steps, 1);
    await tester.pump(const Duration(milliseconds: 300));
    expect(steps, 4);
    expect(ends, 0);
    await g.up();
    expect([steps, ends, taps], [4, 1, 0]);
    await tester.pump(const Duration(seconds: 1));
    expect(steps, 4, reason: 'no timer left');
  });

  testWidgets('no tooltip shows during the hold', (tester) async {
    await pump(tester);
    final g = await tester.startGesture(center(tester));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('More'), findsNothing);
    await g.up();
  });

  testWidgets('a drag that starts on the child before 400 ms changes nothing', (
    tester,
  ) async {
    await pump(tester);
    final g = await tester.startGesture(center(tester));
    await g.moveBy(const Offset(0, 80));
    await tester.pump(const Duration(seconds: 1));
    await g.up();
    expect([steps, ends, taps], [0, 0, 0]);
  });

  testWidgets('a drag inside a scroll view still scrolls it', (tester) async {
    await pump(
      tester,
      around: ListView(
        children: [
          const SizedBox(height: 200),
          KHoldRepeat(
            onStep: () => steps++,
            onEnd: () => ends++,
            child: KIconButton(
              icon: Icons.add,
              tooltip: 'More',
              onPressed: () {},
            ),
          ),
          const SizedBox(height: 1200),
        ],
      ),
    );
    final before = tester.getTopLeft(find.byType(KHoldRepeat)).dy;
    await tester.drag(find.byType(KHoldRepeat), const Offset(0, -100));
    await tester.pump();
    expect(tester.getTopLeft(find.byType(KHoldRepeat)).dy, lessThan(before));
    expect([steps, ends], [0, 0]);
  });

  testWidgets('sliding off the child and releasing ends once', (tester) async {
    await pump(tester);
    final g = await tester.startGesture(center(tester));
    await tester.pump(const Duration(milliseconds: 450));
    await g.moveBy(const Offset(1, 2));
    await tester.pump(const Duration(milliseconds: 200));
    await g.up();
    expect(ends, 1);
  });

  testWidgets('a cancelled pointer ends the hold', (tester) async {
    await pump(tester);
    final g = await tester.startGesture(center(tester));
    await tester.pump(const Duration(milliseconds: 450));
    await g.cancel();
    expect(ends, 1);
    final seen = steps;
    await tester.pump(const Duration(seconds: 1));
    expect(steps, seen);
  });

  testWidgets('the app going to the background ends the hold', (tester) async {
    await pump(tester);
    await tester.startGesture(center(tester));
    await tester.pump(const Duration(milliseconds: 450));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(ends, 1);
    final seen = steps;
    await tester.pump(const Duration(seconds: 1));
    expect(steps, seen);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('leaving the tree while held ends the hold, no timer left', (
    tester,
  ) async {
    await pump(tester);
    await tester.startGesture(center(tester));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpWidget(const SizedBox());
    expect(ends, 1);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('disabled mid-hold: the hold goes on and its end is reported', (
    tester,
  ) async {
    await pump(tester);
    final g = await tester.startGesture(center(tester));
    await tester.pump(const Duration(milliseconds: 450));
    await pump(tester, enabled: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(steps, greaterThan(1));
    await g.up();
    expect(ends, 1);
  });

  testWidgets('disabled before the press: no hold', (tester) async {
    await pump(tester, enabled: false);
    final g = await tester.startGesture(center(tester));
    await tester.pump(const Duration(seconds: 1));
    await g.up();
    expect([steps, ends], [0, 0]);
  });
}
