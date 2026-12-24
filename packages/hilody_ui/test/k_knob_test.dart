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
  testWidgets('drags up or right, commits once and does not scroll', (
    tester,
  ) async {
    final log = await _pump(tester);
    final at = tester.getCenter(find.byType(KKnob));
    final gesture = await tester.startGesture(at);
    await gesture.moveBy(const Offset(0, -kTouchSlop));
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
    await tester.drag(find.byType(KKnob), const Offset(0, -500));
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
    await gesture.moveBy(const Offset(0, -kTouchSlop));
    await gesture.moveBy(const Offset(0, -16));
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
