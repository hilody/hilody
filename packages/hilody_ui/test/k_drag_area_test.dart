import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// What the area told its owner, in order.
Future<List<String>> _pump(
  WidgetTester tester, {
  bool sidewaysTouch = false,
  bool Function(Offset)? touchFrom,
}) async {
  final log = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Center(
        child: SizedBox.square(
          dimension: 300,
          child: KDragArea(
            onStart: (_, _) => log.add('start'),
            onUpdate: (_) => log.add('update'),
            onEnd: () => log.add('end'),
            onCancel: () => log.add('cancel'),
            sidewaysTouch: sidewaysTouch,
            touchFrom: touchFrom,
            onDoubleTap: () => log.add('double'),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    ),
  );
  return log;
}

Future<void> _press(
  WidgetTester tester,
  Offset at, {
  Offset move = Offset.zero,
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final gesture = await tester.startGesture(at, kind: kind);
  if (move != Offset.zero) await gesture.moveBy(move);
  await gesture.up();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('a double tap counts when the second tap lifts unmoved', (
    tester,
  ) async {
    final log = await _pump(tester);
    final at = tester.getCenter(find.byType(KDragArea));
    await _press(tester, at);
    final second = await tester.startGesture(at);
    expect(log, ['start', 'end', 'start']);
    // A finger trembles: still a tap.
    await second.moveBy(const Offset(10, 10));
    await second.up();
    expect(log, ['start', 'end', 'start', 'end', 'double']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('sidewaysTouch: up or down is no drag and no tap, sideways is', (
    tester,
  ) async {
    final log = await _pump(tester, sidewaysTouch: true);
    final at = tester.getCenter(find.byType(KDragArea));
    // Nothing on this page scrolls, so nothing else takes the swipe.
    await _press(tester, at, move: const Offset(0, 40));
    expect(log, ['start', 'cancel']);
    await _press(tester, at);
    expect(log, ['start', 'cancel', 'start', 'end']);
    await tester.pump(const Duration(seconds: 1));
    log.clear();
    await _press(tester, at, move: const Offset(40, 0));
    expect(log, ['start', 'update', 'end']);
    log.clear();
    await _press(
      tester,
      at,
      move: const Offset(0, 40),
      kind: PointerDeviceKind.mouse,
    );
    expect(log, ['start', 'update', 'end']);
  });

  testWidgets('touchFrom: a finger outside is left alone, a mouse is not', (
    tester,
  ) async {
    final log = await _pump(tester, touchFrom: (at) => at.dy < 100);
    final box = tester.getRect(find.byType(KDragArea));
    final low = box.topCenter + const Offset(0, 200);
    await _press(tester, low, move: const Offset(0, -150));
    expect(log, isEmpty);
    // A finger that started inside may leave.
    await _press(
      tester,
      box.topCenter + const Offset(0, 50),
      move: const Offset(0, 150),
    );
    expect(log, ['start', 'update', 'end']);
    log.clear();
    await _press(
      tester,
      low,
      move: const Offset(0, -50),
      kind: PointerDeviceKind.mouse,
    );
    expect(log, ['start', 'update', 'end']);
  });

  testWidgets('a drag starts where the pointer leaves the slop', (
    tester,
  ) async {
    Offset? from;
    final updates = <Offset>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: 300,
            child: KDragArea(
              onStart: (_, _) {},
              onDragStart: (at) => from = at,
              onUpdate: updates.add,
              onEnd: () {},
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(KDragArea)),
    );
    await gesture.moveBy(const Offset(0, -kTouchSlop));
    expect(updates, isEmpty);
    await gesture.moveBy(const Offset(0, -10));
    expect(from, const Offset(150, 150 - kTouchSlop));
    expect(updates, [const Offset(150, 140 - kTouchSlop)]);
    await gesture.up();
  });

  testWidgets('a second press that moves is a plain drag', (tester) async {
    final log = await _pump(tester);
    final at = tester.getCenter(find.byType(KDragArea));
    await _press(tester, at);
    await _press(tester, at, move: const Offset(0, -30));
    expect(log, ['start', 'end', 'start', 'update', 'end']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a press that moved is not the first tap', (tester) async {
    final log = await _pump(tester);
    final at = tester.getCenter(find.byType(KDragArea));
    await _press(tester, at, move: const Offset(0, -30));
    await _press(tester, at);
    expect(log, ['start', 'update', 'end', 'start', 'end']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('two taps far apart are two taps', (tester) async {
    final log = await _pump(tester);
    final at = tester.getCenter(find.byType(KDragArea));
    await _press(tester, at);
    await _press(tester, at + const Offset(0, 60));
    expect(log, isNot(contains('double')));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a mouse has less room to wander than a finger', (tester) async {
    final log = await _pump(tester);
    final at = tester.getCenter(find.byType(KDragArea));
    for (var i = 0; i < 2; i++) {
      await _press(
        tester,
        at,
        move: const Offset(0, 6),
        kind: PointerDeviceKind.mouse,
      );
    }
    expect(log, isNot(contains('double')));
    await tester.pump(const Duration(seconds: 1));
  });
}
