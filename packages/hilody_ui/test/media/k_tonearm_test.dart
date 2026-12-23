import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const _total = Duration(seconds: 200);
final _g = TurntableGeometry(width: 360, unit: 360, topInset: 24);

class _Log {
  final seeks = <Duration>[];
  final scrubs = <Duration?>[];
  final under = <String>[];
  final paints = <int>[];
}

class _Probe extends CustomPainter {
  _Probe(this.paints);
  final List<int> paints;

  @override
  void paint(Canvas canvas, Size size) => paints.add(1);

  @override
  bool shouldRepaint(_Probe old) => false;
}

Widget _page(
  _Log log, {
  Duration position = const Duration(seconds: 100),
  Duration? duration = _total,
  Object? track = 'a',
  bool reduceMotion = false,
  double? lift,
}) => host(
  reduceMotion: reduceMotion,
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 360,
      height: 500,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => log.under.add('tap'),
              onHorizontalDragStart: (_) => log.under.add('sideways'),
              onVerticalDragStart: (_) => log.under.add('down'),
              child: CustomPaint(painter: _Probe(log.paints)),
            ),
          ),
          Positioned.fill(
            child: KTonearm(
              geometry: _g,
              position: position,
              duration: duration,
              track: track,
              onSeek: log.seeks.add,
              onScrub: log.scrubs.add,
              timeLabel: (at) => '${at.inSeconds}',
              semanticLabel: 'Seek',
              semanticValue: '${position.inSeconds} s',
              lift: lift == null ? null : ValueNotifier(lift),
            ),
          ),
        ],
      ),
    ),
  ),
);

/// A point [along] the tube from the pivot at [fraction] of the song.
Offset _onArm(double fraction, [double along = 0.7]) {
  final (tube, _) = _g.armAt(_g.angleOf(fraction));
  return Offset.lerp(_g.pivot, tube, along)!;
}

/// [p] turned about the pivot by [angle].
Offset _turned(Offset p, double angle) {
  final from = p - _g.pivot;
  return _g.pivot +
      Offset(
        from.dx * math.cos(angle) - from.dy * math.sin(angle),
        from.dx * math.sin(angle) + from.dy * math.cos(angle),
      );
}

/// Drags the arm from [press] around the pivot by [angle], in steps.
Future<TestGesture> _turn(
  WidgetTester tester,
  Offset press,
  double angle, {
  int steps = 6,
}) async {
  final finger = await tester.startGesture(press);
  for (var i = 1; i <= steps; i++) {
    await finger.moveTo(_turned(press, angle * i / steps));
    await tester.pump();
  }
  return finger;
}

Finder get _arm => find.descendant(
  of: find.byType(KTonearm),
  matching: find.byType(CustomPaint),
);

/// The arm is drawn at [fraction] of the song.
PaintPattern _drawnAt(double fraction) => paints
  ..something(
    (name, args) =>
        name == #rotate &&
        ((args[0] as double) - _g.angleOf(fraction)).abs() < 1e-3,
  );

/// The arm's shadow is offset by [dx], [dy].
PaintPattern _shadowAt(double dx, double dy) => paints
  ..something(
    (name, args) =>
        name == #translate &&
        ((args[0] as double) - dx).abs() < 1e-6 &&
        ((args[1] as double) - dy).abs() < 1e-6,
  );

/// The arc of the song, 3 wide, that a held arm shows.
final PaintPattern _arcShown = paints
  ..path(style: PaintingStyle.stroke, strokeWidth: 3);

void main() {
  testWidgets('a turn along the record seeks on release, by the angle the '
      'finger went, without a jump at the press', (tester) async {
    // Where the finger holds the tube does not matter.
    for (final along in [0.6, 0.95]) {
      final log = _Log();
      await tester.pumpWidget(
        _page(log, track: along, position: const Duration(seconds: 20)),
      );
      await tester.pumpAndSettle();
      final angle = _g.angleOf(0.9) - _g.angleOf(0.1);
      // Beside the tube, where the finger's own angle is not the arm's.
      final press = _turned(_onArm(0.1, along), 0.06);
      final finger = await _turn(tester, press, angle, steps: 12);
      expect(log.seeks, isEmpty);
      expect(log.scrubs.last!.inSeconds, closeTo(180, 1));
      // It set out from the arm's place, not from the finger's own.
      expect(log.scrubs.first!.inSeconds, inExclusiveRange(20, 100));
      expect(_arm, _drawnAt(0.9));
      await finger.up();
      await tester.pumpAndSettle();
      expect(log.seeks.single.inSeconds, closeTo(180, 1), reason: '$along');
      expect(log.under, isEmpty);
      expect(log.scrubs.last, isNull);
    }
  });

  testWidgets('a press lifts the arm and shows the time, and seeks nothing', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    expect(_arm, isNot(_arcShown));
    final finger = await tester.startGesture(_onArm(0.5));
    await tester.pumpAndSettle();
    expect(_arm, _arcShown);
    expect(_arm, _shadowAt(10, 18.8));
    await finger.up();
    await tester.pumpAndSettle();
    expect(_arm, isNot(_arcShown));
    expect(log.seeks, isEmpty);
    expect(log.under, isEmpty);
  });

  testWidgets('a turn back to where it was pressed seeks nothing', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final press = _onArm(0.5);
    final finger = await _turn(tester, press, 0.1);
    await finger.moveTo(press + const Offset(4, 0));
    await finger.up();
    await tester.pumpAndSettle();
    expect(log.seeks, isEmpty);
  });

  testWidgets('the system taking the finger seeks nothing', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final finger = await _turn(tester, _onArm(0.5), 0.1);
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(log.seeks, isEmpty);
  });

  testWidgets('a song that changes under the finger is not sought', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final finger = await _turn(tester, _onArm(0.5), 0.1);
    await tester.pumpWidget(_page(log, track: 'b'));
    await tester.pump();
    // The drag is gone with its song.
    expect(log.scrubs.last, isNull);
    await finger.moveTo(_turned(_onArm(0.5), 0.15));
    await finger.up();
    await tester.pumpAndSettle();
    expect(log.seeks, isEmpty);

    // Nor one that changed between the press and the drag.
    final next = await tester.startGesture(_onArm(0.5));
    await tester.pumpWidget(_page(log, track: 'c'));
    await next.moveTo(_turned(_onArm(0.5), 0.12));
    await next.moveTo(_turned(_onArm(0.5), 0.15));
    await next.up();
    await tester.pumpAndSettle();
    expect(log.seeks, isEmpty);
  });

  testWidgets('without a length nothing seeks and the page keeps the drag', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log, duration: null));
    final finger = await _turn(tester, _onArm(0), 0.2);
    await finger.up();
    await tester.pumpAndSettle();
    expect(log.seeks, isEmpty);
    expect(log.under, ['sideways']);
  });

  testWidgets('a drag across the record is left to the page', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    // Along the arm, from the pivot: down the page.
    final press = _onArm(0.5);
    final finger = await tester.startGesture(press);
    final away = (press - _g.pivot) / (press - _g.pivot).distance;
    for (var i = 1; i <= 6; i++) {
      await finger.moveTo(press + away * (i * 10));
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(log.under, ['down']);
    expect(log.seeks, isEmpty);
  });

  testWidgets('only the first finger drags', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final first = await tester.startGesture(_onArm(0.5, 0.4), pointer: 1);
    final second = await tester.startGesture(_onArm(0.5, 0.8), pointer: 2);
    for (var i = 1; i <= 6; i++) {
      await second.moveTo(_turned(_onArm(0.5, 0.8), 0.03 * i));
    }
    await second.up();
    await first.up();
    await tester.pumpAndSettle();
    expect(log.seeks, isEmpty);
  });

  testWidgets('only the arm takes touches, in a box at least 48 wide', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final (tube, _) = _g.armAt(_g.angleOf(0.5));
    final d = tube - _g.pivot;
    final side = Offset(-d.dy, d.dx) / d.distance;

    Future<bool> lifts(double off) async {
      final finger = await tester.startGesture(_onArm(0.5) + side * off);
      // The arm that lifts schedules frames; the page under it does not.
      final shown = tester.binding.hasScheduledFrame;
      await finger.up();
      await tester.pumpAndSettle();
      return shown;
    }

    expect(await lifts(23), isTrue);
    expect(await lifts(-23), isTrue);
    expect(await lifts(30), isFalse);
    expect(log.under, ['tap']);
  });

  testWidgets('keys and the screen reader seek five seconds', (tester) async {
    final semantics = tester.ensureSemantics();
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final node = tester.getSemantics(find.bySemanticsLabel('Seek'));
    expect(node, isSemantics(isSlider: true, value: '100 s'));
    final box = tester.getRect(find.bySemanticsLabel('Seek'));
    expect(box.contains(_onArm(0.5)), isTrue);
    expect(box.width, greaterThanOrEqualTo(48));
    // ignore: deprecated_member_use
    final owner = tester.binding.pipelineOwner.semanticsOwner!;
    owner.performAction(node.id, SemanticsAction.increase);
    owner.performAction(node.id, SemanticsAction.decrease);
    expect(log.seeks.map((s) => s.inSeconds), [105, 95]);

    await tester.tapAt(_onArm(0.5));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(log.seeks.map((s) => s.inSeconds), [105, 95, 105, 95]);
    semantics.dispose();
  });

  testWidgets('a new song moves the arm to its place over 400 ms', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    expect(_arm, _drawnAt(0.5));
    await tester.pumpWidget(_page(log, track: 'b', position: Duration.zero));
    expect(_arm, _drawnAt(0.5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(_arm, _drawnAt(0.25));
    await tester.pump(const Duration(milliseconds: 250));
    expect(_arm, _drawnAt(0));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('with reduced motion a new song stands at once', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log, reduceMotion: true));
    await tester.pumpWidget(
      _page(log, reduceMotion: true, track: 'b', position: Duration.zero),
    );
    expect(_arm, _drawnAt(0));
  });

  testWidgets('a value from outside lifts the arm', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log, lift: 0.4));
    expect(_arm, _shadowAt(8, 15.2));
    expect(_arm, isNot(_arcShown));
  });

  testWidgets('a position tick paints the arm alone', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final before = log.paints.length;
    await tester.pumpWidget(_page(log, position: const Duration(seconds: 101)));
    expect(_arm, _drawnAt(0.505));
    expect(log.paints, hasLength(before));
  });
}
