import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/nunito.dart';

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
  double? slop,
  double textScale = 1,
  String Function(Duration)? timeLabel,
}) => host(
  reduceMotion: reduceMotion,
  textScale: textScale,
  _slop(
    slop,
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
                timeLabel: timeLabel ?? (at) => '${at.inSeconds}',
                semanticLabel: 'Seek',
                semanticValue: '${position.inSeconds} s',
                lift: lift == null ? null : ValueNotifier(lift),
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);

/// [child] under a touch slop of [slop] (8 on many phones).
Widget _slop(double? slop, Widget child) => Builder(
  builder: (context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      gestureSettings: slop == null
          ? null
          : DeviceGestureSettings(touchSlop: slop),
    ),
    child: child,
  ),
);

/// A point [along] the tube from the pivot at [fraction] of the song.
Offset _onArm(double fraction, [double along = 0.7]) {
  final (tube, _) = _g.armAt(_g.angleOf(fraction));
  return Offset.lerp(_g.pivot, tube, along)!;
}

/// One dp across the arm at [fraction], towards the end of the song.
Offset _across(double fraction) =>
    Offset.fromDirection(_g.angleOf(fraction) + _g.bend + math.pi / 2);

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
  // Real widths: the test font's digits are twice as wide.
  setUpAll(loadBundledNunito);

  for (final slop in [8.0, 18.0]) {
    testWidgets('slop $slop: a drag begins at the arm\'s place, and a dp is '
        'worth the same wherever the arm is held', (tester) async {
      final head = _g.stylusArm * 0.95;
      final places = <List<int>>[];
      for (final hold in [head, _g.tube / 2, 30.0]) {
        final log = _Log();
        await tester.pumpWidget(
          _page(
            log,
            slop: slop,
            track: hold,
            position: const Duration(seconds: 20),
          ),
        );
        await tester.pumpAndSettle();
        final press = _onArm(0.1, hold / _g.tube);
        final finger = await tester.startGesture(press);
        // Past the slop: the drag is taken there.
        final taken = press + _across(0.1) * (slop + 1);
        await finger.moveTo(taken);
        await tester.pump();
        expect(log.scrubs.single!.inSeconds, closeTo(20, 2), reason: '$hold');
        for (var dp = 10; dp <= 40; dp += 10) {
          await finger.moveTo(taken + _across(0.1) * dp.toDouble());
          await tester.pump();
        }
        places.add([for (final s in log.scrubs) s!.inMilliseconds]);
        expect(log.seeks, isEmpty);
        await finger.up();
        await tester.pumpAndSettle();
        expect(log.seeks.single.inMilliseconds, places.last.last);
        expect(log.under, isEmpty);
        expect(log.scrubs.last, isNull);
      }
      expect(places[1], places[0]);
      expect(places[2], places[0]);
      // The arm turns by the way across it over the stylus's distance.
      final turned = _g.angleOf(0.1) + 40 / _g.stylusArm;
      expect(places.first.last, closeTo(_g.fractionAt(turned) * 200000, 1));
    });

    testWidgets('slop $slop: the stylus goes no faster than the finger, and '
        'back from past an end it is where it was', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_page(log, slop: slop));
      final press = _onArm(0.5, 30 / _g.tube);
      final finger = await tester.startGesture(press);
      final taken = press + _across(0.5) * (slop + 1);
      await finger.moveTo(taken);
      await finger.moveTo(taken + _across(0.5) * 10);
      await tester.pump();
      final at = log.scrubs.last!;
      final fraction = at.inMilliseconds / 200000;
      expect(
        (_g.stylusAt(fraction) - _g.stylusAt(0.5)).distance,
        inInclusiveRange(9, 10.01),
      );
      for (final far in [400.0, -400.0]) {
        await finger.moveTo(taken + _across(0.5) * far);
        await tester.pump();
        expect(log.scrubs.last, far > 0 ? _total : Duration.zero);
        await finger.moveTo(taken + _across(0.5) * 10);
        await tester.pump();
        expect(log.scrubs.last, at);
      }
      await finger.up();
      await tester.pumpAndSettle();
      expect(log.seeks.single, at);
    });

    testWidgets('slop $slop: a short drag seeks', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_page(log, slop: slop));
      final press = _onArm(0.5);
      final finger = await tester.startGesture(press);
      final taken = press + _across(0.5) * (slop + 1);
      await finger.moveTo(taken);
      await finger.moveTo(taken + _across(0.5) * 4);
      await finger.up();
      await tester.pumpAndSettle();
      expect(log.seeks.single.inSeconds, inExclusiveRange(101, 110));
    });

    testWidgets('slop $slop: a drag back to where it began seeks nothing', (
      tester,
    ) async {
      final log = _Log();
      // So long a song that 2 dp are many seconds.
      const hour = Duration(hours: 1);
      await tester.pumpWidget(_page(log, slop: slop, duration: hour));
      final press = _onArm(100 / 3600);
      final across = _across(100 / 3600);
      final taken = press + across * (slop + 1);
      for (final back in [Offset.zero, across * 1.5]) {
        final finger = await tester.startGesture(press);
        await finger.moveTo(taken);
        await finger.moveTo(taken + across * 30);
        await finger.moveTo(taken + back);
        await finger.up();
        await tester.pumpAndSettle();
      }
      expect(log.seeks, isEmpty);
    });

    testWidgets('slop $slop: a drag within a second of its start seeks '
        'nothing', (tester) async {
      final log = _Log();
      const short = Duration(seconds: 20);
      await tester.pumpWidget(
        _page(
          log,
          slop: slop,
          duration: short,
          position: const Duration(seconds: 10),
        ),
      );
      final press = _onArm(0.5);
      final finger = await tester.startGesture(press);
      final taken = press + _across(0.5) * (slop + 1);
      await finger.moveTo(taken);
      // 4 dp of a 20 second song are under a second.
      await finger.moveTo(taken + _across(0.5) * 4);
      await finger.up();
      await tester.pumpAndSettle();
      expect(log.seeks, isEmpty);
    });
  }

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

  testWidgets('at a song change under a finger the arm sets out from where '
      'it is drawn', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final finger = await _turn(tester, _onArm(0.5), 0.2);
    final held = log.scrubs.last!.inMilliseconds / 200000;
    expect(held, greaterThan(0.6));
    await tester.pumpWidget(_page(log, track: 'b', position: Duration.zero));
    expect(_arm, _drawnAt(held));
    await finger.up();
    await tester.pumpAndSettle();
    expect(_arm, _drawnAt(0));
    expect(log.seeks, isEmpty);
  });

  testWidgets('a press stops the travel to a new song; it goes on without a '
      'drag', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    await tester.pumpWidget(_page(log, track: 'b', position: Duration.zero));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final finger = await tester.startGesture(_onArm(0.25));
    await tester.pumpAndSettle();
    expect(_arm, _drawnAt(0.25));
    await finger.up();
    await tester.pumpAndSettle();
    expect(_arm, _drawnAt(0));
    expect(log.seeks, isEmpty);
  });

  testWidgets('a drag during the travel begins where the arm is drawn', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    await tester.pumpWidget(_page(log, track: 'b', position: Duration.zero));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final press = _onArm(0.25);
    final finger = await tester.startGesture(press);
    await tester.pump(const Duration(milliseconds: 150));
    await finger.moveTo(press + _across(0.25) * 19);
    await tester.pump();
    expect(log.scrubs.single!.inSeconds, closeTo(50, 1));
    await finger.cancel();
    await tester.pumpAndSettle();
  });

  for (final (scale, text) in [(1.0, '1:02:03'), (2.0, '1:02:03')]) {
    testWidgets('$text at ${scale}x: the length ends where the arc ends, '
        'clear of it', (tester) async {
      final log = _Log();
      await tester.pumpWidget(
        _page(log, textScale: scale, timeLabel: (_) => text),
      );
      final finger = await tester.startGesture(_onArm(0.5));
      await tester.pumpAndSettle();
      final places = <Offset>[];
      expect(
        _arm,
        paints..everything((name, args) {
          if (name == #drawParagraph) places.add(args[1] as Offset);
          return true;
        }),
      );
      // The arm disposes its painters: measure the same text again.
      final context = tester.element(find.byType(KTonearm));
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: Theme.of(context).textTheme.labelMedium!.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.linear(scale),
      )..layout();
      // The length is written last.
      final length = places.last & painter.size;
      painter.dispose();
      final radius = _g.stylusArm * 1.03;
      Offset on(double f) =>
          _g.pivot + Offset.fromDirection(_g.angleOf(f) + _g.bend, radius);
      expect(length.right, closeTo(on(1).dx, 0.5));
      for (var f = 0.0; f <= 1; f += 0.01) {
        // Half the arc's width.
        expect(length.inflate(1.5).contains(on(f)), isFalse, reason: '$f');
      }
      await finger.up();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('the times have a dark shade, for a light ground', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log, timeLabel: (_) => '1:02:03'));
    final finger = await tester.startGesture(_onArm(0.5));
    await tester.pumpAndSettle();
    final at =
        _g.pivot +
        Offset.fromDirection(_g.angleOf(1) + _g.bend, _g.stylusArm * 1.03);
    final dark = await tester.runAsync(() async {
      final image = await captureImage(find.byType(KTonearm).evaluate().single);
      final data = (await image.toByteData())!;
      var dark = 0;
      // The box of the length: under the arc's end, ending there.
      for (var y = at.dy.toInt() + 4; y < at.dy + 20; y++) {
        for (var x = at.dx.toInt() - 40; x < at.dx; x++) {
          final i = (y * image.width + x) * 4;
          final alpha = data.getUint8(i + 3);
          if (alpha > 40 && data.getUint8(i) < alpha ~/ 3) dark++;
        }
      }
      image.dispose();
      return dark;
    });
    expect(dark, greaterThan(20));
    await finger.up();
    await tester.pumpAndSettle();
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

  testWidgets('the shadow is drawn once, then moved, turned and faded', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final drawn = debugTonearmShadows;
    final finger = await _turn(tester, _onArm(0.5), 0.1);
    await tester.pumpAndSettle();
    await finger.cancel();
    await tester.pumpWidget(_page(log, track: 'b', position: Duration.zero));
    await tester.pumpAndSettle();
    expect(debugTonearmShadows, drawn);
    expect(_arm, paints..everything((name, _) => name != #saveLayer));
    // Another pixel ratio: drawn again.
    tester.view.devicePixelRatio = 2.75;
    await tester.pumpWidget(_page(log, track: 'b', position: Duration.zero));
    expect(debugTonearmShadows, drawn + 1);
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
