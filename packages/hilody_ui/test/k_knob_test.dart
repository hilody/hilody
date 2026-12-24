import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// What the knob told its owner, in order.
class _Log {
  final changes = <double>[];
  var commits = 0;
  var cancels = 0;
  var value = 0.0;
}

Future<_Log> _pump(WidgetTester tester, {double value = 0}) async {
  final log = _Log()..value = value;
  await tester.pumpWidget(
    MaterialApp(
      theme: buildHilodyTheme(brightness: Brightness.light),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => ListView(
            children: [
              const SizedBox(height: 100),
              Align(
                child: KKnob(
                  value: log.value,
                  min: -12,
                  max: 12,
                  step: 0.5,
                  pageStep: 3,
                  label: 'Bass',
                  valueText: (v) => '$v',
                  semanticText: (v) => '$v dB',
                  onChanged: (v) => setState(() {
                    log.value = v;
                    log.changes.add(v);
                  }),
                  onCommitted: () => log.commits++,
                  onCanceled: () => log.cancels++,
                ),
              ),
              const SizedBox(height: 900),
            ],
          ),
        ),
      ),
    ),
  );
  return log;
}

void main() {
  testWidgets('a finger turns it sideways, commits once, does not scroll', (
    tester,
  ) async {
    final log = await _pump(tester);
    final at = tester.getCenter(find.byType(KKnob));
    final gesture = await tester.startGesture(at);
    await gesture.moveBy(const Offset(kTouchSlop, 0));
    await gesture.moveBy(const Offset(24, 0));
    expect(log.value, 3);
    // Once it turns, a finger that wanders up or down changes nothing.
    await gesture.moveBy(const Offset(0, -80));
    await gesture.moveBy(const Offset(-8, 0));
    await tester.pump();
    expect(log.value, 2);
    expect(log.commits, 0);
    expect(tester.getCenter(find.byType(KKnob)), at);
    await gesture.up();
    expect(log.commits, 1);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a finger swiping up scrolls the page, also when it turns', (
    tester,
  ) async {
    final log = await _pump(tester, value: 4);
    final at = tester.getCenter(find.byType(KKnob));
    final gesture = await tester.startGesture(at);
    for (var i = 0; i < 5; i++) {
      await gesture.moveBy(const Offset(2, -20));
    }
    await gesture.moveBy(const Offset(80, 0));
    await tester.pump();
    expect(tester.getCenter(find.byType(KKnob)).dy, lessThan(at.dy - 50));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log.changes, isEmpty);
    expect(log.commits + log.cancels, 0);
    // The next press works, and the swipe was not the first of two taps.
    await tester.tap(find.byType(KKnob));
    await tester.pump(const Duration(seconds: 1));
    expect(log.changes, isEmpty);
    await tester.drag(find.byType(KKnob), const Offset(40, 0));
    expect(log.value, greaterThan(4));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('two short slanted swipes are not a double tap', (tester) async {
    final log = await _pump(tester, value: 4);
    for (var i = 0; i < 2; i++) {
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(KKnob)),
      );
      // Past the slop, but not yet by its sideways part alone.
      await gesture.moveBy(const Offset(17, 10));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(log.value, 4);
    expect(log.commits, 0);
  });

  testWidgets('a slanted swipe that begins sideways turns it', (tester) async {
    final log = await _pump(tester);
    final at = tester.getCenter(find.byType(KKnob));
    final gesture = await tester.startGesture(at);
    for (final to in const [
      Offset(13.5, 12.6),
      Offset(15, 16),
      Offset(19, 17),
      Offset(80, 17),
    ]) {
      await gesture.moveTo(at + to);
    }
    await gesture.up();
    await tester.pump(const Duration(seconds: 1));
    expect(log.value, greaterThan(6));
    expect(log.commits, 1);
  });

  testWidgets('a new finger turns it while an idle one still rests on it', (
    tester,
  ) async {
    final log = await _pump(tester);
    final at = tester.getCenter(find.byType(KKnob));
    final first = await tester.startGesture(at, pointer: 21);
    await first.moveBy(const Offset(kTouchSlop, 0));
    await first.moveBy(const Offset(16, 0));
    final idle = await tester.startGesture(at, pointer: 22);
    await first.up();
    await tester.pump();
    expect(log.value, 2);
    final next = await tester.startGesture(at, pointer: 23);
    await next.moveBy(const Offset(kTouchSlop, 0));
    await next.moveBy(const Offset(16, 0));
    await tester.pump();
    expect(log.value, 4);
    await next.up();
    await idle.up();
    // All lifted: an up swipe is the page's again.
    await tester.drag(find.byType(KKnob), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(log.value, 4);
    expect(tester.getCenter(find.byType(KKnob)).dy, lessThan(at.dy));
  });

  testWidgets('a mouse drags it up or right and does not scroll', (
    tester,
  ) async {
    final log = await _pump(tester);
    final at = tester.getCenter(find.byType(KKnob));
    final gesture = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, -kPrecisePointerPanSlop));
    await gesture.moveBy(const Offset(0, -16));
    await gesture.moveBy(const Offset(8, 0));
    await tester.pump();
    expect(log.value, 3);
    expect(log.commits, 0);
    expect(tester.getCenter(find.byType(KKnob)), at);
    await gesture.up();
    expect(log.commits, 1);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('stays in range and a press alone changes nothing', (
    tester,
  ) async {
    final log = await _pump(tester, value: 2.3);
    await tester.tap(find.byType(KKnob));
    await tester.pump(const Duration(seconds: 1));
    expect(log.changes, isEmpty);
    expect(log.commits, 0);
    await tester.drag(find.byType(KKnob), const Offset(500, 0));
    expect(log.value, 12);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a cancelled drag reports a cancel, not a commit', (
    tester,
  ) async {
    final log = await _pump(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(KKnob)),
    );
    await gesture.moveBy(const Offset(kTouchSlop, 0));
    await gesture.moveBy(const Offset(16, 0));
    await gesture.cancel();
    expect(log.cancels, 1);
    expect(log.commits, 0);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a double tap goes to 0', (tester) async {
    final log = await _pump(tester, value: 4);
    await tester.tap(find.byType(KKnob));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byType(KKnob));
    await tester.pump(const Duration(seconds: 1));
    expect(log.value, 0);
    expect(log.commits, 1);
  });

  testWidgets('wheel and keys step it, each step committed', (tester) async {
    final log = await _pump(tester);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final at = tester.getCenter(find.byType(KKnob));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendEventToBinding(pointer.hover(at));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -50)));
    await tester.pump();
    expect(log.value, 0.5);
    expect(tester.getCenter(find.byType(KKnob)), at);
    for (final (key, expected) in [
      (LogicalKeyboardKey.arrowUp, 1.0),
      (LogicalKeyboardKey.arrowRight, 1.5),
      (LogicalKeyboardKey.arrowDown, 1.0),
      (LogicalKeyboardKey.arrowLeft, 0.5),
      (LogicalKeyboardKey.pageUp, 3.5),
      (LogicalKeyboardKey.pageDown, 0.5),
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
      expect(log.value, expected, reason: key.keyLabel);
    }
    expect(log.commits, 7);
  });

  testWidgets('shows a focus ring for the keyboard', (tester) async {
    await _pump(tester);
    bool ring() => tester.widget<KFocusRing>(find.byType(KFocusRing)).focused;
    expect(ring(), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(ring(), isTrue);
    await tester.tap(find.byType(KKnob));
    await tester.pump(const Duration(seconds: 1));
    expect(ring(), isFalse);
  });

  testWidgets('is a slider for screen readers', (tester) async {
    final semantics = tester.ensureSemantics();
    final log = await _pump(tester, value: 3);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Bass')),
      isSemantics(
        isSlider: true,
        value: '3.0 dB',
        increasedValue: '3.5 dB',
        decreasedValue: '2.5 dB',
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    tester.semantics.decrease(find.semantics.byLabel('Bass'));
    await tester.pump();
    expect(log.value, 2.5);
    expect(log.commits, 1);
    semantics.dispose();
  });

  testWidgets('without focus the wheel scrolls the page', (tester) async {
    final log = await _pump(tester);
    final before = tester.getCenter(find.byType(KKnob));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(before));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 50)));
    await tester.pump();
    expect(log.changes, isEmpty);
    expect(tester.getCenter(find.byType(KKnob)).dy, before.dy - 50);
  });
}
