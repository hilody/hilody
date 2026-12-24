import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';
import 'seek_band_hit.dart';
import 'seek_drag_tracker.dart';
import 'seek_focus_tracker.dart';
import 'turntable_geometry.dart';

/// The touch box of the arm is never narrower than this.
const double tonearmTouch = 48;

/// How far a finger lifts the arm: a held one, against 1 of the swipe's value.
const double _heldLift = 0.6;

const Duration _liftTime = Duration(milliseconds: 200);
const Duration _newSongTime = KMotion.slow;

/// A finger this near to where its drag began has not moved the arm.
const double _homeReach = 2;

/// How many times the arm's shadow was drawn.
@visibleForTesting
int debugTonearmShadows = 0;

/// The arm's blurred shadow as a picture of [box], in the arm's own
/// coordinates: the pivot at the origin, the tube to the right. A live blur
/// would run again each frame.
typedef _Shadow = ({ui.Image image, Rect box});

_Shadow _drawShadow(TurntableGeometry g, double ratio) {
  debugTonearmShadows++;
  final u = g.unit / 100;
  // The arm and three sigmas of its blur.
  final left = -17 * u, top = -12 * u;
  final width = ((g.tube + g.head + 8 * u - left) * ratio).ceil();
  final height = ((16 * u - top) * ratio).ceil();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(ratio)
    ..translate(-left, -top)
    ..saveLayer(
      null,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(sigmaX: 1.2 * u, sigmaY: 1.2 * u),
    );
  _drawArm(canvas, g, shadow: true);
  canvas.restore();
  final picture = recorder.endRecording();
  final image = picture.toImageSync(width, height);
  picture.dispose();
  return (
    image: image,
    box: Rect.fromLTWH(left, top, width / ratio, height / ratio),
  );
}

/// The tonearm, over the stage of the turntable ([geometry]): it shows the
/// position in the song and is the seek bar.
///
/// A finger put on the arm and moved across it, or at least as much sideways as
/// up or down, turns the arm and seeks on release: the stylus goes as far as
/// the finger went across, wherever the arm is held. A tap only lifts the arm
/// and shows the time. A drag steeply up or down along the arm is left to the
/// others. Left/Right and the screen reader's increase and
/// decrease seek by [keyStep]. Only the arm takes touches.
class KTonearm extends StatefulWidget {
  const KTonearm({
    super.key,
    required this.geometry,
    required this.position,
    required this.duration,
    required this.onSeek,
    required this.timeLabel,
    this.length,
    this.track,
    this.enabled = true,
    this.lift,
    this.onScrub,
    this.semanticLabel,
    this.semanticValue,
    this.keyStep = const Duration(seconds: 5),
  });

  final TurntableGeometry geometry;
  final Duration position;

  /// Null or zero: drawn, not seekable.
  final Duration? duration;

  /// Shown as the length while [duration] is null; never makes it seekable.
  final Duration? length;

  /// Identity of the playing item: a drag never seeks another one, and the arm
  /// moves to a new one's place.
  final Object? track;
  final bool enabled;
  final ValueChanged<Duration> onSeek;

  /// The time under the finger while it drags; null when that ends.
  final ValueChanged<Duration?>? onScrub;
  final String Function(Duration at) timeLabel;

  /// 0 to 1: the arm is lifted from outside, as while the records move.
  final ValueListenable<double>? lift;

  final String? semanticLabel;
  final String? semanticValue;
  final Duration keyStep;

  @override
  State<KTonearm> createState() => _KTonearmState();
}

class _KTonearmState extends State<KTonearm> with TickerProviderStateMixin {
  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: _newSongTime,
    value: 1,
  );
  late final AnimationController _held = AnimationController(
    vsync: this,
    duration: _liftTime,
  );

  /// Where the arm stood when the song changed.
  double _from = 0;

  final _fingers = <int>{};
  int? _finger;
  Offset _down = Offset.zero;

  /// Where the finger is, known here before its drag is.
  Offset _fingerAt = Offset.zero;
  Object? _downTrack;
  bool _cancelled = false;

  /// Where the drag began: the finger, and the place the arm had.
  Offset _origin = Offset.zero;
  double _originPlace = 0;

  /// The drag is back where it began: nothing to seek.
  bool _home = false;

  final _drag = SeekDragTracker();
  final _node = FocusNode();
  late final _focus = SeekFocusTracker(() {
    if (mounted) setState(() {});
  });
  Duration? _scrubbed;

  /// For one arm length and pixel ratio.
  _Shadow? _shadow;
  (double, double)? _shadowFor;

  _Shadow _shadowAt(double ratio) {
    final key = (widget.geometry.unit, ratio);
    if (key != _shadowFor) {
      _shadow?.image.dispose();
      _shadow = _drawShadow(widget.geometry, ratio);
      _shadowFor = key;
    }
    return _shadow!;
  }

  bool get _seekable =>
      widget.enabled && (widget.duration?.inMilliseconds ?? 0) > 0;

  bool get _keyboard => _focus.keyboardFocus(dragging: _drag.dragging);

  /// The place of [KTonearm.position] in the song.
  double _real(KTonearm w) {
    final total = w.duration?.inMilliseconds ?? 0;
    return total > 0
        ? (w.position.inMilliseconds / total).clamp(0.0, 1.0)
        : 0.0;
  }

  /// What the arm shows without a finger dragging it.
  double _resting(KTonearm w) => _move.value >= 1
      ? _real(w)
      : ui.lerpDouble(
          _from,
          _real(w),
          Curves.easeInOut.transform(_move.value),
        )!;

  double get _shown => _drag.fraction ?? _resting(widget);

  @override
  void didUpdateWidget(KTonearm old) {
    super.didUpdateWidget(old);
    final newTrack = widget.track != old.track;
    // Where it is drawn now, under a finger or not.
    if (newTrack) _from = _drag.fraction ?? _resting(old);
    if (newTrack || !_seekable) _drag.drop();
    if (newTrack) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _move.value = 1;
      } else {
        _move.forward(from: 0);
      }
    }
    if (_scrubbed != null && !_drag.dragging) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reportScrub();
      });
    }
  }

  @override
  void dispose() {
    final onScrub = widget.onScrub;
    if (_scrubbed != null && onScrub != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onScrub(null));
    }
    _focus.dispose();
    _node.dispose();
    _move.dispose();
    _held.dispose();
    _shadow?.image.dispose();
    super.dispose();
  }

  Duration _at(double fraction) => Duration(
    milliseconds: (widget.duration!.inMilliseconds * fraction).round(),
  );

  void _reportScrub() {
    final drag = _drag.fraction;
    final now = drag == null || !_seekable ? null : _at(drag);
    if (now == _scrubbed) return;
    _scrubbed = now;
    widget.onScrub?.call(now);
  }

  void _seekBy(Duration delta) {
    if (!_seekable) return;
    var target = widget.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (target > widget.duration!) target = widget.duration!;
    widget.onSeek(target);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final direction = _focus.arrowKey(event);
    if (direction == null || !_seekable) return KeyEventResult.ignored;
    _seekBy(widget.keyStep * direction);
    return KeyEventResult.handled;
  }

  /// Lifts the arm and shows the time while a finger is on it.
  void _raise() {
    final up = _fingers.isNotEmpty && _seekable;
    if (MediaQuery.disableAnimationsOf(context)) {
      _held.value = up ? 1 : 0;
    } else if (up) {
      _held.forward();
    } else {
      _held.reverse();
    }
  }

  void _pointer(PointerEvent event) {
    if (!mounted) return;
    if (event is PointerDownEvent) {
      _fingers.add(event.pointer);
      if (_finger == null) {
        _finger = event.pointer;
        _down = _fingerAt = event.localPosition;
        // The travel to a new song waits under the finger.
        _move.stop();
        _downTrack = widget.track;
        _cancelled = false;
        _focus.pointerDown();
      }
      _raise();
    } else if (event is PointerMoveEvent) {
      if (event.pointer == _finger) _fingerAt = event.localPosition;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _fingers.remove(event.pointer);
      if (event.pointer == _finger) {
        _finger = null;
        _cancelled = event is PointerCancelEvent;
        if (!_drag.seeking && _move.value < 1) _move.forward();
      }
      _raise();
    }
  }

  /// The place the arm has when the finger stands at [p]: the arm turned from
  /// where the drag began by the finger's way across it, over the stylus's
  /// distance from the pivot.
  double _dragged(Offset p) {
    final g = widget.geometry;
    final angle = g.angleOf(_originPlace);
    final line = angle + g.bend;
    final way = p - _origin;
    final across = way.dy * math.cos(line) - way.dx * math.sin(line);
    final place = g.fractionAt(angle + across / g.stylusArm);
    _home =
        way.distance <= _homeReach ||
        (place - _originPlace).abs() * widget.duration!.inMilliseconds < 1000;
    return place;
  }

  void _dragStart(DragStartDetails d) {
    // The song changed between the press and the drag: not this one's.
    if (!_seekable || widget.track != _downTrack) return;
    _originPlace = _shown;
    _origin = _fingerAt;
    _move.value = 1;
    _drag.start(
      fraction: _dragged(_origin),
      track: widget.track,
      originY: 0,
      globalY: 0,
      cancelUp: null,
    );
    setState(() {});
    _reportScrub();
  }

  void _dragUpdate(DragUpdateDetails d) {
    if (!_drag.dragging) return;
    _drag.update(fraction: _dragged(d.localPosition), globalY: 0);
    setState(() {});
    _reportScrub();
  }

  void _endDrag({required bool commit}) {
    final wasSeeking = _drag.seeking;
    final seekTo = _drag
        .end(commit: commit && _seekable && !_home, track: widget.track)
        .seekTo;
    if (wasSeeking) setState(() {});
    _reportScrub();
    if (seekTo != null) widget.onSeek(_at(seekTo));
  }

  /// Whether a move of [delta] from the press is the arm's: along the record
  /// there (across the line from the pivot to the finger), or sideways, which
  /// would else swipe the record.
  bool _runsAlong(Offset delta) {
    // Half a pixel: a drag at 45° counts as sideways.
    if (delta.dy.abs() - delta.dx.abs() < 0.5) return true;
    final from = _down - widget.geometry.pivot;
    return (delta.dx * from.dy - delta.dy * from.dx).abs() >=
        (delta.dx * from.dx + delta.dy * from.dy).abs();
  }

  /// The arm's line at [fraction]: tube, then head.
  (Offset, Offset, Offset) _line(double fraction) {
    final g = widget.geometry;
    final angle = g.angleOf(fraction);
    final (tube, head) = g.armAt(angle);
    return (g.pivot, tube, head);
  }

  double get _touchHalf =>
      math.max(tonearmTouch / 2, 0.05 * widget.geometry.unit);

  bool _onArm(Offset p) {
    final (pivot, tube, head) = _line(_shown);
    return math.min(_distanceTo(p, pivot, tube), _distanceTo(p, tube, head)) <=
        _touchHalf;
  }

  static double _distanceTo(Offset p, Offset a, Offset b) {
    final along = b - a;
    final at =
        (((p - a).dx * along.dx + (p - a).dy * along.dy) /
                along.distanceSquared)
            .clamp(0.0, 1.0);
    return (p - (a + along * at)).distance;
  }

  Map<Type, GestureRecognizerFactory> _gestures(BuildContext context) {
    final settings = MediaQuery.maybeGestureSettingsOf(context);
    return {
      // Takes the tap so it does not fall to the record.
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
            TapGestureRecognizer.new,
            (r) => r
              ..gestureSettings = settings
              ..onTap = () {
                _focus.pointerFocuses();
                _node.requestFocus();
              },
          ),
      if (_seekable || _drag.seeking)
        AlongDragRecognizer:
            GestureRecognizerFactoryWithHandlers<AlongDragRecognizer>(
              AlongDragRecognizer.new,
              (r) => r
                ..gestureSettings = settings
                ..isFree = (() => _fingers.isEmpty)
                ..runsAlong = _runsAlong
                ..onStart = _dragStart
                ..onUpdate = _dragUpdate
                ..onEnd = ((_) => _endDrag(commit: !_cancelled))
                ..onCancel = (() => _endDrag(commit: false)),
            ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = (theme.textTheme.labelMedium ?? const TextStyle()).copyWith(
      color: Colors.white,
      fontSize: 11,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final g = widget.geometry;
    // The place it goes to: no rebuild follows the move to a new song.
    final (pivot, tube, head) = _line(_drag.fraction ?? _real(widget));
    final box = Rect.fromPoints(
      pivot,
      tube,
    ).expandToInclude(Rect.fromPoints(tube, head)).inflate(_touchHalf);
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: ExcludeSemantics(
              child: CustomPaint(
                painter: _ArmPainter(
                  geometry: g,
                  shadow: _shadowAt(MediaQuery.devicePixelRatioOf(context)),
                  resting: () => _shown,
                  move: _move,
                  held: _held,
                  outside: widget.lift,
                  keyboard: _keyboard ? theme.colorScheme.primary : null,
                  touchHalf: _touchHalf,
                  at: widget.timeLabel,
                  duration: _seekable ? widget.duration : null,
                  position: widget.position,
                  length: widget.duration ?? widget.length,
                  style: style,
                  scaler: MediaQuery.textScalerOf(context),
                  fraction: _shown,
                ),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: box,
            child: Semantics(
              container: true,
              slider: true,
              enabled: _seekable,
              label: widget.semanticLabel,
              value: widget.semanticValue,
              increasedValue: widget.semanticValue,
              decreasedValue: widget.semanticValue,
              onIncrease: _seekable && widget.semanticValue != null
                  ? () => _seekBy(widget.keyStep)
                  : null,
              onDecrease: _seekable && widget.semanticValue != null
                  ? () => _seekBy(-widget.keyStep)
                  : null,
              child: Focus(
                focusNode: _node,
                onKeyEvent: _onKey,
                onFocusChange: _focus.focusChanged,
                child: const SizedBox.expand(),
              ),
            ),
          ),
          SeekBandHit(
            onBand: _onArm,
            onPointer: _pointer,
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: _gestures(context),
              excludeFromSemantics: true,
            ),
          ),
        ],
      ),
    );
  }
}

const Color _capLight = Color(0xFF303135);
const Color _capDark = Color(0xFF0D0D0F);
const Color _mountTop = Color(0xFF2B2C2F);
const Color _mountFoot = Color(0xFF18191B);
const Color _headTop = Color(0xFF34353A);
const Color _headFoot = Color(0xFF1F2023);
const Color _cartridge = Color(0xFF0C0C0E);
const Color _stylusColour = Color(0xFFD8D6D4);
const List<Color> _metal = [
  Color(0xFF55585C),
  Color(0xFF8B8E93),
  Color(0xFFBDC0C3),
  Color(0xFFD6D8DB),
  Color(0xFF919498),
  Color(0xFF606368),
];
const List<double> _metalStops = [0.35, 0.45, 0.5, 0.53, 0.56, 0.65];

/// The arm with its pivot at the origin, the tube to the right; [shadow] is its
/// silhouette.
void _drawArm(
  Canvas canvas,
  TurntableGeometry geometry, {
  required bool shadow,
}) {
  final u = geometry.unit / 100;
  final tube = geometry.tube;
  Paint fill(Color color) => Paint()..color = shadow ? Colors.black : color;
  Paint shaded(List<Color> colors, [List<double>? stops]) {
    final paint = fill(Colors.black);
    if (!shadow) {
      paint.shader = ui.Gradient.linear(
        Offset(0, -3.6 * u),
        Offset(0, 3.6 * u),
        colors,
        stops,
      );
    }
    return paint;
  }

  RRect box(double x, double y, double w, double h, double r) =>
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x * u, y * u, w * u, h * u),
        Radius.circular(r * u),
      );

  // The counterweight and the mount.
  final cap = Offset(-7.5 * u, 0);
  final capPaint = fill(Colors.black);
  if (!shadow) {
    capPaint.shader = ui.Gradient.radial(
      cap.translate(-1.4 * u, -1.4 * u),
      6 * u,
      [_capLight, _capDark],
    );
  }
  canvas.drawCircle(cap, 4.6 * u, capPaint);
  if (!shadow) {
    for (final (r, alpha) in const [(3.4, 0.08), (2.2, 0.06)]) {
      canvas.drawCircle(
        cap,
        r * u,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Color.fromRGBO(255, 255, 255, alpha),
      );
    }
  }
  canvas
    ..drawRRect(
      box(-4.5, -3.6, 9, 7.2, 1.2),
      shaded(const [_mountTop, _mountFoot]),
    )
    ..drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(4 * u, -1.1 * u, tube - 6 * u, 2.2 * u),
        Radius.circular(1.1 * u),
      ),
      shaded(_metal, _metalStops),
    )
    ..drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(tube - 3.2 * u, -1.5 * u, 3.6 * u, 3 * u),
        Radius.circular(0.6 * u),
      ),
      shaded(_metal, _metalStops),
    )
    // The head, bent from the tube's end.
    ..save()
    ..translate(tube, 0)
    ..rotate(tonearmHeadBend);
  final head = geometry.head;
  canvas
    ..drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, -2.9 * u, head, 5.8 * u),
        Radius.circular(u),
      ),
      shaded(const [_headTop, _headFoot], const [0.1, 0.9]),
    )
    // The finger lift.
    ..save()
    ..translate(head * 0.7, -2.9 * u)
    ..rotate(-24 * math.pi / 180)
    ..drawRRect(box(0, -3.5, 0.9, 3.8, 0.45), shaded(_metal, _metalStops))
    ..restore();
  if (!shadow) {
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(head - 1.6 * u, -2.9 * u, 1.6 * u, 5.8 * u),
          Radius.circular(0.6 * u),
        ),
        fill(_cartridge),
      )
      ..drawCircle(
        Offset(geometry.stylusAlongHead, 0),
        0.55 * u,
        fill(_stylusColour),
      );
  }
  canvas.restore();
}

/// The arm with its shadow and, while held, the arc of the song outside the
/// stylus's way with the time and the length.
class _ArmPainter extends CustomPainter {
  _ArmPainter({
    required this.geometry,
    required this.shadow,
    required this.resting,
    required this.fraction,
    required this.move,
    required this.held,
    required this.outside,
    required this.keyboard,
    required this.touchHalf,
    required this.at,
    required this.duration,
    required this.position,
    required this.length,
    required this.style,
    required this.scaler,
  }) : super(repaint: Listenable.merge([move, held, ?outside]));

  final TurntableGeometry geometry;
  final _Shadow shadow;

  /// The place shown now, read at paint time: it moves with [move].
  final double Function() resting;
  final double fraction;
  final Animation<double> move;
  final Animation<double> held;
  final ValueListenable<double>? outside;
  final Color? keyboard;
  final double touchHalf;
  final String Function(Duration at) at;
  final Duration? duration;
  final Duration position;
  final Duration? length;
  final TextStyle style;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final place = resting();
    final angle = geometry.angleOf(place);
    final lift = math.max(
      held.value * _heldLift,
      (outside?.value ?? 0).clamp(0.0, 1.0),
    );
    if (held.value > 0) _arc(canvas, size, place, held.value);
    canvas
      ..save()
      ..translate(geometry.pivot.dx, geometry.pivot.dy)
      ..rotate(angle)
      // Further away and paler the higher the arm is.
      ..save()
      ..translate(4 + lift * 10, 8 + lift * 18);
    final image = shadow.image;
    canvas
      ..drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        shadow.box,
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, 0.45 - lift * 0.3)
          ..filterQuality = FilterQuality.low,
      )
      ..restore();
    _drawArm(canvas, geometry, shadow: false);
    canvas.restore();
    if (keyboard case final color?) _ring(canvas, angle, color);
  }

  void _arc(Canvas canvas, Size size, double place, double shown) {
    final radius = geometry.stylusArm * 1.03;
    Offset on(double f) {
      final a = geometry.angleOf(f) + geometry.bend;
      return geometry.pivot + Offset(math.cos(a), math.sin(a)) * radius;
    }

    Path way(double to) => Path()
      ..addArc(
        Rect.fromCircle(center: geometry.pivot, radius: radius),
        geometry.angleOf(0) + geometry.bend,
        geometry.angleOf(to) - geometry.angleOf(0),
      );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3
      ..color = Color.fromRGBO(255, 255, 255, 0.3 * shown);
    canvas.drawPath(way(1), line);
    canvas.drawPath(
      way(place),
      line..color = Colors.white.withValues(alpha: shown),
    );
    final total = duration;
    final now = total == null
        ? position
        : Duration(milliseconds: (total.inMilliseconds * place).round());
    final start = on(0), end = on(1);
    _text(canvas, size, at(now), shown, (_, ascent) {
      return start + Offset(8, 4 - ascent);
    });
    // Under the arc's end and ending there: the arc runs up and away from it.
    if (length case final length?) {
      _text(canvas, size, at(length), shown, (width, _) {
        return end + Offset(-width, 4);
      });
    }
  }

  /// [text] with its top left corner at [corner] of its width and ascent, kept
  /// on the stage.
  void _text(
    Canvas canvas,
    Size size,
    String text,
    double shown,
    Offset Function(double width, double ascent) corner,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(
          color: style.color!.withValues(alpha: shown),
          // Read on a light ground too.
          shadows: [
            Shadow(color: Color.fromRGBO(0, 0, 0, 0.6 * shown), blurRadius: 4),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final from = corner(
      painter.width,
      painter.computeDistanceToActualBaseline(TextBaseline.alphabetic),
    );
    final x = from.dx
        .clamp(4.0, math.max(4.0, size.width - painter.width - 4))
        .toDouble();
    painter.paint(canvas, Offset(x, from.dy));
    painter.dispose();
  }

  /// The keyboard focus ring: the outline of the touch box.
  void _ring(Canvas canvas, double angle, Color color) {
    final (tube, head) = geometry.armAt(angle);
    Path capsule(Offset a, Offset b) {
      final d = b - a;
      final turn = math.atan2(d.dy, d.dx);
      return Path()
        ..addArc(
          Rect.fromCircle(center: a, radius: touchHalf),
          turn + math.pi / 2,
          math.pi,
        )
        ..arcTo(
          Rect.fromCircle(center: b, radius: touchHalf),
          turn - math.pi / 2,
          math.pi,
          false,
        )
        ..close();
    }

    canvas.drawPath(
      Path.combine(
        PathOperation.union,
        capsule(geometry.pivot, tube),
        capsule(tube, head),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_ArmPainter old) =>
      old.geometry != geometry ||
      old.shadow != shadow ||
      old.fraction != fraction ||
      old.keyboard != keyboard ||
      old.duration != duration ||
      old.length != length ||
      old.style != style ||
      old.scaler != scaler ||
      old.outside != outside ||
      (held.value > 0 && old.position != position);
}
