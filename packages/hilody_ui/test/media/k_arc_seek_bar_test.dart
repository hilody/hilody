import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/media/skin_overlay_painter.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const _total = Duration(seconds: 100);
final _g = ArcGeometry(width: 360);
final _rest = _g.track(0);
final _out = _g.track(1);

/// What the bar and the things under it were told.
class _Log {
  final seeks = <Duration>[];
  final events = <String>[];
  final out = <double>[];
  final scrubs = <Duration?>[];
  final times = <Duration>[];
  final under = <String>[];
}

/// A custom thumb that is no sprite, as a round animated one.
class _RoundThumb implements KSkinThumb {
  @override
  Size get size => const Size(16, 16);
  @override
  Offset get anchor => const Offset(0.5, 0.5);
  @override
  bool get animated => false;
  @override
  KSkinMotion? get bob => null;
  @override
  KSkinMotion? get sway => null;
  @override
  KSkinMotion? get bounce => null;
  @override
  double get pulse => 0;
  @override
  KSkinMotion? get bounce => null;
  @override
  double get pulse => 0;
  @override
  KSkinColor? get tint => null;
  @override
  Map<String, KSkinColor> get recolor => const {};
  @override
  void paint(
    Canvas canvas,
    Rect dst, {
    required double time,
    required bool playing,
    required bool motion,
    Color? tint,
    Map<String, Color> recolorColours = const {},
  }) {}
}

Widget _page(
  _Log log, {
  Duration position = const Duration(seconds: 20),
  Duration? duration = _total,
  Object? track = 'a',
  bool playing = false,
  bool enabled = true,
  bool reduceMotion = false,
  KSeekSkinStyle? skin,
  ArcGeometry? geometry,
  double? slop,
  bool gone = false,
  KFlatLook look = const KFlatLook(),
  Duration? length,
  double textScale = 1,
  String Function(Duration at)? timeLabel,
  Uint8List? levels,
}) => host(
  reduceMotion: reduceMotion,
  _slop(
    slop,
    textScale,
    SizedBox(
      width: (geometry ?? _g).width,
      height: 500,
      child: Stack(
        children: [
          // The cover under the bar, with the page's gestures.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => log.under.add('tap'),
              onHorizontalDragStart: (_) => log.under.add('sideways'),
              onVerticalDragStart: (_) => log.under.add('down'),
            ),
          ),
          if (!gone)
            Positioned(
              left: 0,
              top: 0,
              child: KArcSeekBar(
                geometry: geometry ?? _g,
                position: position,
                duration: duration,
                length: length,
                track: track,
                look: look,
                enabled: enabled,
                playing: playing,
                skin: skin,
                levels: levels,
                onSeek: log.seeks.add,
                onSeekStart: () => log.events.add('start'),
                onSeekEnd: () => log.events.add('end'),
                onScrub: log.scrubs.add,
                onOut: log.out.add,
                timeLabel:
                    timeLabel ??
                    (at) {
                      log.times.add(at);
                      return '${at.inSeconds}s';
                    },
                cancelLabel: 'Release to cancel',
                semanticLabel: 'Seek',
                semanticValue: '0:20 of 1:40',
              ),
            ),
        ],
      ),
    ),
  ),
);

/// [child] at the top left, under a touch slop of [slop] (8 on many phones).
Widget _slop(double? slop, double textScale, Widget child) => Builder(
  builder: (context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      gestureSettings: slop == null
          ? null
          : DeviceGestureSettings(touchSlop: slop),
      textScaler: TextScaler.linear(textScale),
    ),
    child: Align(alignment: Alignment.topLeft, child: child),
  ),
);

/// The times as they are painted: the middle, turn and size of each box.
List<({Offset centre, double turn, Size size})> _timeBoxes(
  WidgetTester tester,
) {
  final times = tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .where((p) => '${p.painter.runtimeType}' == '_TimesPainter')
      .single;
  final canvas = _BoxCanvas();
  times.painter!.paint(canvas, tester.getSize(find.byType(KArcSeekBar)));
  return canvas.boxes;
}

/// Reads each time's box while its paragraph is still alive.
class _BoxCanvas extends TestRecordingCanvas {
  final boxes = <({Offset centre, double turn, Size size})>[];
  var _centre = Offset.zero;
  var _turn = 0.0;
  var _fit = 1.0;

  @override
  void noSuchMethod(Invocation call) {
    final args = call.positionalArguments;
    if (call.memberName == #translate) {
      _centre = Offset(args[0] as double, args[1] as double);
      _fit = 1;
    } else if (call.memberName == #rotate) {
      _turn = args[0] as double;
    } else if (call.memberName == #scale) {
      _fit = args[0] as double;
    } else if (call.memberName == #drawParagraph) {
      final text = args[0] as ui.Paragraph;
      boxes.add((
        centre: _centre,
        turn: _turn,
        size: Size(text.longestLine, text.height) * _fit,
      ));
    }
  }
}

/// How far a turned box reaches left and right of its middle.
double _reach(double turn, Size size) =>
    (size.width * math.cos(turn).abs() + size.height * math.sin(turn).abs()) /
    2;

String _clock(Duration at) {
  String two(int n) => '$n'.padLeft(2, '0');
  final minutes = at.inMinutes % 60;
  final seconds = two(at.inSeconds % 60);
  return at.inHours > 0
      ? '${at.inHours}:${two(minutes)}:$seconds'
      : '$minutes:$seconds';
}

/// What the bar's painter of type [name] draws; empty when it is not there.
List<Symbol> _drawn(WidgetTester tester, String name) {
  final canvas = TestRecordingCanvas();
  for (final paint in tester.widgetList<CustomPaint>(
    find.byType(CustomPaint),
  )) {
    if ('${paint.painter.runtimeType}' != name) continue;
    paint.painter!.paint(canvas, tester.getSize(find.byType(KArcSeekBar)));
  }
  return [for (final call in canvas.invocations) call.invocation.memberName];
}

/// Lets the travel finish (250 out, 400 back).
Future<void> _travel(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

Offset _tangent(ArcTrack track, double fraction) =>
    Offset.fromDirection(track.slope(fraction));

/// Presses on the resting track at [from] and drags to its [to].
Future<TestGesture> _dragAlong(
  WidgetTester tester,
  double from,
  double to,
) async {
  final finger = await tester.startGesture(_rest.point(from));
  await finger.moveBy(_tangent(_rest, from) * 20);
  await _travel(tester);
  await finger.moveTo(_rest.point(to));
  await tester.pump();
  return finger;
}

void main() {
  testWidgets('rests with nothing ticking and no times', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(log.out, isEmpty);
    expect(log.times, isEmpty);
    expect(tester.getSize(find.byType(KArcSeekBar)), Size(360, _g.barHeight));
  });

  for (final (what, change) in [
    ('a new song', (_Log log) => _page(log, track: 'b')),
    ('play', (_Log log) => _page(log, playing: true)),
  ]) {
    testWidgets('$what brings it out for three seconds', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_page(log));
      await tester.pumpWidget(change(log));
      await _travel(tester);
      expect(log.out.last, 1);
      expect(log.times, contains(_total));
      await tester.pump(const Duration(milliseconds: 2400));
      expect(log.out.last, 1);
      await tester.pump(const Duration(milliseconds: 200));
      await _travel(tester);
      expect(log.out.last, 0);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('a tap brings it out, seeks nothing and goes back after 1.4 s', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    await tester.tapAt(_rest.point(0.6));
    await _travel(tester);
    expect(log.out.last, 1);
    expect(log.seeks, isEmpty);
    expect(log.under, isEmpty);
    await tester.pump(const Duration(milliseconds: 800));
    expect(log.out.last, 1);
    await tester.pump(const Duration(milliseconds: 200));
    await _travel(tester);
    expect(log.out.last, 0);
  });

  testWidgets('a tap that wobbles short of the slop seeks nothing', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log, slop: 8));
    for (final wobble in [4.5, 6.0, 7.5]) {
      final finger = await tester.startGesture(_rest.point(0.6));
      await finger.moveBy(_tangent(_rest, 0.6) * wobble);
      await _travel(tester);
      expect(log.out.last, 1, reason: '$wobble');
      await finger.up();
      await tester.pump();
      expect(log.seeks, isEmpty, reason: '$wobble');
      expect(log.events, isEmpty, reason: '$wobble');
      await tester.pump(const Duration(seconds: 2));
      await _travel(tester);
    }
  });

  for (final slop in [8.0, 18.0]) {
    testWidgets('a finger that trembles inside a slop of $slop never seeks', (
      tester,
    ) async {
      final log = _Log();
      await tester.pumpWidget(_page(log, slop: slop));
      final along = _tangent(_rest, 0.6);
      for (final way in [along, Offset(-along.dy, along.dx)]) {
        for (final size in [0.5, 1.0, 4.0]) {
          final finger = await tester.startGesture(_rest.point(0.6));
          for (var i = 0; i < 200; i++) {
            await finger.moveBy(way * (i.isEven ? size : -size));
            await tester.pump(const Duration(milliseconds: 8));
          }
          await finger.up();
          await tester.pump();
          expect(log.events, isEmpty, reason: '$way $size');
          expect(log.seeks, isEmpty, reason: '$way $size');
          await tester.pump(const Duration(seconds: 2));
          await _travel(tester);
        }
      }
    });
  }

  testWidgets('a second finger never drags, the first one across the track', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    // Across the track where it rises, short of the page's slop on each axis,
    // so the page has not taken it yet.
    final along = _tangent(_rest, 0.95);
    final first = await tester.startGesture(_rest.point(0.95));
    await first.moveBy(Offset(-along.dy, along.dx) * 19);
    await _travel(tester);
    for (final cancel in [true, false]) {
      final second = await tester.startGesture(_out.point(0.5));
      await second.moveBy(_tangent(_out, 0.5) * 30);
      await tester.pump();
      cancel ? await second.cancel() : await second.up();
      await tester.pump();
      expect(log.events, isEmpty, reason: '$cancel');
      expect(log.seeks, isEmpty, reason: '$cancel');
    }
    await first.up();
    await tester.pump(const Duration(seconds: 2));
  });

  for (final cancel in [false, true]) {
    for (final dragging in [false, true]) {
      testWidgets('a second finger\'s ${cancel ? 'cancel' : 'tap'} leaves the '
          '${dragging ? 'dragging' : 'resting'} first one its drag', (
        tester,
      ) async {
        final log = _Log();
        await tester.pumpWidget(_page(log));
        final first = await tester.startGesture(_rest.point(0.3));
        if (dragging) await first.moveTo(_rest.point(0.4));
        await _travel(tester);
        final second = await tester.startGesture(_out.point(0.7));
        cancel ? await second.cancel() : await second.up();
        await first.moveTo(_rest.point(0.6));
        await first.up();
        await tester.pump();
        expect(log.seeks.single.inMilliseconds, closeTo(60000, 50));
        await tester.pump(const Duration(seconds: 5));
      });
    }
  }

  testWidgets('never goes back under a finger', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final finger = await tester.startGesture(_rest.point(0.6));
    await _travel(tester);
    await tester.pumpWidget(_page(log, track: 'b'));
    await tester.pump(const Duration(seconds: 5));
    await _travel(tester);
    expect(log.out.last, 1);
    await finger.up();
    await tester.pump(const Duration(milliseconds: 1500));
    await _travel(tester);
    expect(log.out.last, 0);
  });

  for (final dragging in [false, true]) {
    testWidgets('removed under a ${dragging ? 'dragging' : 'resting'} finger '
        'it does nothing more', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_page(log));
      final finger = await tester.startGesture(_rest.point(0.3));
      if (dragging) await finger.moveBy(_tangent(_rest, 0.3) * 30);
      await _travel(tester);
      await tester.pumpWidget(_page(log, gone: true));
      await finger.moveBy(const Offset(10, 0));
      await finger.up();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(log.seeks, isEmpty);
      // A timer left behind fails the test when it ends.
    });
  }

  testWidgets('never goes back under a second finger', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final first = await tester.startGesture(_rest.point(0.3));
    await _travel(tester);
    final second = await tester.startGesture(_out.point(0.7));
    await first.up();
    await tester.pump(const Duration(seconds: 5));
    await _travel(tester);
    expect(log.out.last, 1);
    await second.up();
    await tester.pump(const Duration(milliseconds: 1500));
    await _travel(tester);
    expect(log.out.last, 0);
  });

  testWidgets('a drag along the track seeks on release', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final finger = await _dragAlong(tester, 0.3, 0.7);
    expect(log.seeks, isEmpty);
    expect(find.text('70s'), findsOneWidget);
    expect(log.scrubs.last!.inSeconds, 70);
    await finger.up();
    await tester.pump();
    expect(log.seeks.single.inMilliseconds, closeTo(70000, 50));
    expect(log.events, ['start', 'end']);
    expect(log.scrubs.last, isNull);
    expect(log.under, isEmpty);
    expect(find.text('70s'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  for (final (from, back) in [(0.95, -20.0), (0.05, 20.0)]) {
    testWidgets('a resting drag from $from keeps its time while the bar '
        'travels out', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_page(log));
      final at = _rest.point(from) + _tangent(_rest, from) * back;
      final finger = await tester.startGesture(_rest.point(from));
      await finger.moveTo(at);
      await tester.pump();
      final fraction = _rest.fractionAt(at);
      final time = Duration(milliseconds: (100000 * fraction).round());
      final bubble = find.text('${time.inSeconds}s');
      Matcher over(ArcTrack track) =>
          closeTo(track.point(fraction).dy - arcBandHalf - seekBubbleGap, 4);
      expect(tester.getBottomLeft(bubble).dy, over(_rest));
      await _travel(tester);
      expect(log.scrubs.last, time);
      // The bubble moves with the bar.
      expect(tester.getBottomLeft(bubble).dy, over(_out));
      await finger.up();
      await tester.pump();
      expect(log.seeks, [time]);
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('reduced motion measures against the pressed track too', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log, reduceMotion: true));
    final finger = await _dragAlong(tester, 0.3, 0.7);
    await finger.up();
    await tester.pump();
    expect(log.seeks.single.inMilliseconds, closeTo(70000, 50));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a drag into the circle cancels', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final finger = await _dragAlong(tester, 0.3, 0.7);
    // 48 above the press counts, not above the bar, which moved 37 out.
    await finger.moveBy(const Offset(0, -120));
    await tester.pump();
    expect(find.text('Release to cancel'), findsOneWidget);
    await finger.up();
    await tester.pump();
    expect(log.seeks, isEmpty);
    expect(log.events, ['start', 'end']);
    await tester.pump(const Duration(seconds: 2));
  });

  for (final width in [360.0, 393.0, 412.0]) {
    for (final pressedOut in [false, true]) {
      testWidgets('a level drag from the right end to the left seeks, $width '
          'wide, pressed ${pressedOut ? 'out' : 'at rest'}', (tester) async {
        final log = _Log();
        final g = ArcGeometry(width: width);
        final track = g.track(pressedOut ? 1 : 0);
        await tester.pumpWidget(_page(log, geometry: g));
        if (pressedOut) {
          await tester.tapAt(g.track(0).point(0.5));
          await _travel(tester);
        }
        final from = track.point(0.97);
        final finger = await tester.startGesture(from);
        final to = track.point(0).dx;
        for (var x = from.dx - 20; x > to; x -= 20) {
          await finger.moveTo(Offset(x, from.dy));
          await tester.pump(const Duration(milliseconds: 30));
          expect(find.text('Release to cancel'), findsNothing, reason: '$x');
        }
        await finger.moveTo(Offset(to, from.dy));
        await finger.up();
        await tester.pump();
        expect(log.seeks.single, lessThan(const Duration(seconds: 15)));
        await tester.pump(const Duration(seconds: 5));
      });
    }

    testWidgets('following the track back to 0 seeks there, $width wide', (
      tester,
    ) async {
      final log = _Log();
      final g = ArcGeometry(width: width);
      await tester.pumpWidget(_page(log, geometry: g));
      final finger = await tester.startGesture(g.track(0).point(0.97));
      for (var i = 9; i >= 0; i--) {
        await finger.moveTo(g.track(0).point(i / 10));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await finger.up();
      await tester.pump();
      expect(log.seeks, [Duration.zero]);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('following the track on to the end seeks there, $width wide', (
      tester,
    ) async {
      final log = _Log();
      final g = ArcGeometry(width: width);
      await tester.pumpWidget(_page(log, geometry: g));
      final finger = await tester.startGesture(g.track(0).point(0.03));
      for (var i = 1; i <= 10; i++) {
        await finger.moveTo(g.track(0).point(i / 10));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Release to cancel'), findsNothing, reason: '$i');
      }
      await finger.up();
      await tester.pump();
      expect(log.seeks, [_total]);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets(
      'a drag up cancels from the middle and both ends, $width wide',
      (tester) async {
        final log = _Log();
        final g = ArcGeometry(width: width);
        await tester.pumpWidget(_page(log, geometry: g));
        for (final fraction in [0.03, 0.5, 0.97]) {
          final track = g.track(0);
          final finger = await tester.startGesture(track.point(fraction));
          await finger.moveBy(_tangent(track, fraction) * 20);
          await finger.moveBy(const Offset(0, -120));
          await tester.pump();
          expect(find.text('Release to cancel'), findsOneWidget);
          await finger.up();
          await tester.pump();
          expect(log.seeks, isEmpty, reason: '$fraction');
          await tester.pump(const Duration(seconds: 5));
          await _travel(tester);
        }
      },
    );
  }

  for (final width in [360.0, 412.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('long times stay on the screen and off the track, '
          '$width wide at $scale', (tester) async {
        final g = ArcGeometry(width: width);
        final track = g.track(1);
        for (final length in const [
          Duration(minutes: 2, seconds: 29),
          Duration(minutes: 12, seconds: 34),
          Duration(hours: 10, minutes: 48, seconds: 37),
        ]) {
          await tester.pumpWidget(const SizedBox());
          await tester.pumpWidget(
            _page(
              _Log(),
              geometry: g,
              textScale: scale,
              position: length,
              duration: length,
              timeLabel: _clock,
            ),
          );
          await tester.tapAt(g.track(0).point(0.5));
          await tester.pump();
          // All the way out, the slide in included.
          for (var i = 0; i < 9; i++) {
            await tester.pump(const Duration(milliseconds: 30));
            if (find.byType(Opacity).evaluate().isEmpty) continue;
            for (final box in _timeBoxes(tester)) {
              // Nothing is drawn while its place is still past the side.
              if (box.size.isEmpty) continue;
              final reach = _reach(box.turn, box.size);
              expect(box.centre.dx - reach, greaterThanOrEqualTo(-0.01));
              expect(box.centre.dx + reach, lessThanOrEqualTo(width + 0.01));
            }
          }
          final boxes = _timeBoxes(tester);
          expect(boxes, hasLength(2));
          for (final (i, box) in boxes.indexed) {
            // Along the box's own axis, clear of the end and its round thumb.
            final end = track.point(i.toDouble()) - box.centre;
            final along =
                end.dx * math.cos(box.turn) + end.dy * math.sin(box.turn);
            expect(
              along.abs() - box.size.width / 2,
              greaterThanOrEqualTo(8),
              reason: '${_clock(length)} end $i',
            );
          }
          await tester.pump(const Duration(seconds: 2));
        }
      });
    }
  }

  testWidgets('a drag across the track is left to the page', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    // At the right end the track rises: across it is neither axis.
    for (final (fraction, taker) in [(0.4, 'down'), (0.95, 'down')]) {
      final along = _tangent(_rest, fraction);
      final across = Offset(-along.dy, along.dx);
      final finger = await tester.startGesture(_rest.point(fraction));
      for (var i = 0; i < 6; i++) {
        await finger.moveBy(across * 10);
      }
      await finger.up();
      await tester.pump();
      expect(log.under, [taker]);
      expect(log.seeks, isEmpty);
      expect(log.events, isEmpty);
      log.under.clear();
      await tester.pump(const Duration(seconds: 2));
    }
  });

  testWidgets('a flat drag that leaves the rising end is left to the page', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    // 40 degrees below level: wider than tall, yet across the track there.
    final step = Offset.fromDirection(40 * math.pi / 180, 5);
    final finger = await tester.startGesture(_rest.point(0.95));
    for (var i = 0; i < 12; i++) {
      await finger.moveBy(step);
    }
    await finger.up();
    await tester.pump();
    expect(log.under, ['sideways']);
    expect(log.events, isEmpty);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a cancelled touch never seeks', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final finger = await _dragAlong(tester, 0.3, 0.7);
    await finger.cancel();
    await tester.pump();
    expect(log.seeks, isEmpty);
    expect(log.events, ['start', 'end']);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('removed during a drag it says the scrub is over', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final finger = await _dragAlong(tester, 0.3, 0.7);
    expect(log.scrubs.last, isNotNull);
    await tester.pumpWidget(_page(log, gone: true));
    await tester.pump();
    expect(log.scrubs.last, isNull);
    await finger.up();
  });

  testWidgets('the first song to arrive does not bring it out', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log, track: null));
    await tester.pumpWidget(_page(log));
    await _travel(tester);
    expect(log.out, isEmpty);
  });

  for (final (stroke, mark) in [
    (KFlatStroke.dots, #drawCircle),
    (KFlatStroke.dashes, #drawPath),
  ]) {
    testWidgets('paints ${stroke.name} along the track', (tester) async {
      final log = _Log();
      await tester.pumpWidget(
        _page(
          log,
          look: KFlatLook(stroke: stroke, thumb: KSeekThumb.none),
        ),
      );
      await tester.tapAt(_rest.point(0.5));
      await _travel(tester);
      // More than the whole line and its played part.
      final marks = _drawn(tester, '_ArcPainter').where((c) => c == mark);
      expect(marks.length, greaterThan(4));
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('off the band nothing is taken', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final above = _rest.point(0.5) - const Offset(0, 30);
    await tester.tapAt(above);
    await tester.dragFrom(above, const Offset(80, 0));
    await tester.dragFrom(above, const Offset(0, 80));
    await tester.pump();
    expect(log.under, ['tap', 'sideways', 'down']);
    expect(log.seeks, isEmpty);
    expect(log.out, isEmpty);
  });

  testWidgets('without a duration it is drawn and takes no drag', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log, duration: null));
    await tester.dragFrom(_rest.point(0.3), const Offset(80, 0));
    await tester.pump();
    expect(log.under, ['sideways']);
    expect(log.seeks, isEmpty);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Seek')),
      isSemantics(isSlider: true, isEnabled: false),
    );
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a known length is shown and does not make it seekable', (
    tester,
  ) async {
    final log = _Log();
    await tester.pumpWidget(_page(log, duration: null, length: _total));
    await tester.dragFrom(_rest.point(0.3), const Offset(80, 0));
    await _travel(tester);
    expect(log.under, ['sideways']);
    expect(log.seeks, isEmpty);
    expect(log.times.last, _total);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('disabled it is not seekable', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log, enabled: false));
    await tester.dragFrom(_rest.point(0.3), const Offset(80, 0));
    expect(log.seeks, isEmpty);
    await tester.pump(const Duration(seconds: 2));
  });

  for (final afterStart in [true, false]) {
    testWidgets(
      'a song changed ${afterStart ? 'during' : 'before'} the drag is not '
      'sought',
      (tester) async {
        final log = _Log();
        await tester.pumpWidget(_page(log));
        final finger = await tester.startGesture(_rest.point(0.3));
        final step = _tangent(_rest, 0.3) * 20;
        if (afterStart) await finger.moveBy(step);
        await tester.pumpWidget(_page(log, track: 'b'));
        await finger.moveBy(step);
        await finger.moveBy(step);
        await finger.up();
        await tester.pump();
        expect(log.seeks, isEmpty);
        expect(log.events, afterStart ? ['start', 'end'] : isEmpty);
        await tester.pump(const Duration(seconds: 5));
      },
    );
  }

  testWidgets('left and right seek five seconds and keep it out', (
    tester,
  ) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    final log = _Log();
    await tester.pumpWidget(_page(log));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await _travel(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(log.seeks, const [Duration(seconds: 25), Duration(seconds: 15)]);
    expect(_drawn(tester, '_RingPainter'), contains(#drawPath));
    await tester.pump(const Duration(seconds: 5));
    await _travel(tester);
    expect(log.out.last, 1);
  });

  testWidgets('is a slider with the straight bar\'s actions', (tester) async {
    final handle = tester.ensureSemantics();
    final log = _Log();
    await tester.pumpWidget(_page(log));
    final node = tester.getSemantics(find.bySemanticsLabel('Seek'));
    expect(
      node,
      isSemantics(
        isSlider: true,
        isEnabled: true,
        value: '0:20 of 1:40',
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    node.owner!.performAction(node.id, ui.SemanticsAction.increase);
    expect(log.seeks, const [Duration(seconds: 25)]);
    await tester.pump(const Duration(seconds: 5));
    handle.dispose();
  });

  testWidgets('reduced motion fades between the two places', (tester) async {
    final log = _Log();
    await tester.pumpWidget(_page(log, reduceMotion: true));
    await tester.tapAt(_rest.point(0.5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Told the end at once, while the fade still runs.
    expect(log.out, [1]);
    final fade = tester.widget<Opacity>(
      find.descendant(
        of: find.byType(KArcSeekBar),
        matching: find.byType(Opacity),
      ),
    );
    expect(fade.opacity, inExclusiveRange(0, 1));
    await tester.pump(const Duration(seconds: 2));
    await _travel(tester);
    expect(log.out, [1, 0]);
  });

  testWidgets('the bent bar hands the loudness to a skin that follows it', (
    tester,
  ) async {
    final image = (await tester.runAsync(
      () => createTestImage(width: 8, height: 8),
    ))!;
    addTearDown(image.dispose);
    final log = _Log();
    await tester.pumpWidget(
      _page(
        log,
        levels: Uint8List.fromList([
          for (var i = 0; i < 100; i++) i < 50 ? 40 : 220,
        ]),
        skin: KSeekSkinStyle(
          skin: KSeekSkin(
            thumb: KSpriteThumb(
              image: image,
              size: const Size(16, 16),
              pulse: 0.3,
            ),
          ),
          colours: const KResolvedSkinColours(
            track: KSeekColors(a: Color(0xFFFF0000), b: Color(0xFFFF0000)),
          ),
        ),
      ),
    );
    await tester.tapAt(_rest.point(0.5));
    await _travel(tester);
    final layer = tester.widget<KSeekSkinLayer>(find.byType(KSeekSkinLayer));
    // The position is in the quiet part.
    expect(layer.loudness, closeTo(0, 0.01));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('the bent bar hands the loudness to a skin that follows it', (
    tester,
  ) async {
    final image = (await tester.runAsync(
      () => createTestImage(width: 8, height: 8),
    ))!;
    addTearDown(image.dispose);
    final log = _Log();
    await tester.pumpWidget(
      _page(
        log,
        levels: Uint8List.fromList([
          for (var i = 0; i < 100; i++) i < 50 ? 40 : 220,
        ]),
        skin: KSeekSkinStyle(
          skin: KSeekSkin(
            thumb: KSpriteThumb(
              image: image,
              size: const Size(16, 16),
              pulse: 0.3,
            ),
          ),
          colours: const KResolvedSkinColours(
            track: KSeekColors(a: Color(0xFFFF0000), b: Color(0xFFFF0000)),
          ),
        ),
      ),
    );
    await tester.tapAt(_rest.point(0.5));
    await _travel(tester);
    final layer = tester.widget<KSeekSkinLayer>(find.byType(KSeekSkinLayer));
    // The position is in the quiet part.
    expect(layer.loudness, closeTo(0, 0.01));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a sprite thumb lies along the track, a round one stays up', (
    tester,
  ) async {
    final image = (await tester.runAsync(
      () => createTestImage(width: 8, height: 8),
    ))!;
    addTearDown(image.dispose);
    for (final (thumb, turned) in <(KSkinThumb, bool)>[
      (KSpriteThumb(image: image, size: const Size(16, 16)), true),
      (_RoundThumb(), false),
    ]) {
      final log = _Log();
      final skin = KSeekSkin(thumb: thumb);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _page(
          log,
          position: const Duration(seconds: 90),
          skin: KSeekSkinStyle(
            skin: skin,
            colours: const KResolvedSkinColours(
              track: KSeekColors(a: Color(0xFFFF0000), b: Color(0xFFFF0000)),
            ),
          ),
        ),
      );
      await tester.tapAt(_rest.point(0.5));
      await _travel(tester);
      final layer = tester.widget<KSeekSkinLayer>(find.byType(KSeekSkinLayer));
      expect(layer.head, _out.point(0.9));
      expect(layer.turn, turned ? _out.slope(0.9) : 0);
      expect(layer.turn.abs(), turned ? greaterThan(math.pi / 36) : 0);
      // A bob moves across the track, also under a thumb that stays up.
      expect(layer.slope, _out.slope(0.9));
      final painter = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((c) => c.painter)
          .whereType<SkinOverlayPainter>()
          .single;
      expect(painter.slope, _out.slope(0.9));
      await tester.pump(const Duration(seconds: 2));
    }
  });
}
