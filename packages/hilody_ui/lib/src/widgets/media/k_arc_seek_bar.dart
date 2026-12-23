import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'arc_geometry.dart';
import 'flat_stroke_pattern.dart';
import 'k_seek_skin.dart';
import 'k_seek_skin_layer.dart';
import 'k_seek_state.dart';
import 'seek_colors.dart';
import 'seek_glow.dart';
import 'seek_look.dart';
import 'seek_thumb_painter.dart';

/// How long the bar stays out after a new song or play.
const Duration arcShowHold = Duration(seconds: 3);

const Duration _travelOut = Duration(milliseconds: 250);
const Duration _travelBack = Duration(milliseconds: 400);

/// The flat seek bar bent along the lower edge of a round cover
/// ([geometry]), in a box as wide as the cover and [ArcGeometry.barHeight]
/// tall, laid over the cover's top left corner.
///
/// At rest it is a thin light line on the cover with the played part marked.
/// A new [track] or play brings it out: it moves past the edge,
/// grows to the thickness of [look] and shows the two times at its ends;
/// [onOut] tells the page how far out it is. It goes back [arcShowHold] after
/// coming out.
/// Reduced motion cross fades between the two places instead.
class KArcSeekBar extends StatefulWidget {
  const KArcSeekBar({
    super.key,
    required this.geometry,
    required this.position,
    required this.duration,
    required this.onSeek,
    required this.timeLabel,
    this.track,
    this.enabled = true,
    this.look = const KFlatLook(),
    this.skin,
    this.playing = false,
    this.waiting = false,
    this.animateSkin = true,
    this.onOut,
    this.onSeekStart,
    this.onSeekEnd,
    this.onScrub,
    this.cancelLabel,
    this.semanticLabel,
    this.semanticValue,
    this.keyStep = const Duration(seconds: 5),
  });

  final ArcGeometry geometry;
  final Duration position;

  /// Null or zero: drawn, not seekable.
  final Duration? duration;

  /// Identity of the playing item: a drag never seeks another one, and a new
  /// one brings the bar out.
  final Object? track;

  /// False: drawn, not seekable.
  final bool enabled;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onSeekStart;
  final VoidCallback? onSeekEnd;

  /// The time under the finger while it drags; null when that ends.
  final ValueChanged<Duration?>? onScrub;

  /// Time text of the ends and of the bubble.
  final String Function(Duration at) timeLabel;

  /// Bubble text while a drag into the circle cancels; null: no cancel.
  final String? cancelLabel;

  /// Thickness, stroke, thumb and colours. Its effect is not drawn.
  final KFlatLook look;

  /// A plugin skin; [look]'s colours should be `skin.colours.track`.
  final KSeekSkinStyle? skin;

  /// The user's play state: turning true brings the bar out.
  final bool playing;

  /// Playing but no sound yet: a skin stands still.
  final bool waiting;
  final bool animateSkin;

  /// 0 (at rest) to 1 (out), on every step of the travel; with reduced motion
  /// only the two ends.
  final ValueChanged<double>? onOut;

  final String? semanticLabel;
  final String? semanticValue;
  final Duration keyStep;

  @override
  State<KArcSeekBar> createState() => _KArcSeekBarState();
}

class _KArcSeekBarState extends State<KArcSeekBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _out = AnimationController(
    vsync: this,
    duration: _travelOut,
    reverseDuration: _travelBack,
    // Reduced motion keeps the length of the cross fade.
    animationBehavior: AnimationBehavior.preserve,
  )..addListener(_reportOut);
  Timer? _back;

  /// Where the bar is going.
  bool _wantOut = false;
  double _reported = 0;
  bool _reduce = false;

  bool get _seekable =>
      widget.enabled && (widget.duration?.inMilliseconds ?? 0) > 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(KArcSeekBar old) {
    super.didUpdateWidget(old);
    final newTrack = widget.track != old.track;
    final started = widget.playing && !old.playing;
    // The first song to arrive is not a change of song.
    if (started || (newTrack && old.track != null && widget.track != null)) {
      // Not while building: [KArcSeekBar.onOut] may rebuild the page.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _show(arcShowHold);
      });
      WidgetsBinding.instance.scheduleFrame();
    }
  }

  @override
  void dispose() {
    _back?.cancel();
    _out.dispose();
    super.dispose();
  }

  void _reportOut() {
    final value = _reduce ? (_wantOut ? 1.0 : 0.0) : _out.value;
    if (value == _reported) return;
    _reported = value;
    widget.onOut?.call(value);
  }

  /// Brings the bar out and sends it back after [hold].
  void _show(Duration hold) {
    _back?.cancel();
    _back = null;
    if (!_wantOut) {
      setState(() => _wantOut = true);
      _out.forward();
      _reportOut();
    }
    _back = Timer(hold, () {
      _back = null;
      setState(() => _wantOut = false);
      _out.reverse();
      _reportOut();
    });
  }

  Duration _at(double fraction) => Duration(
    milliseconds: (widget.duration!.inMilliseconds * fraction).round(),
  );

  @override
  Widget build(BuildContext context) {
    final g = widget.geometry;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final timeStyle = (theme.textTheme.labelMedium ?? const TextStyle())
        .copyWith(
          color: scheme.onSurface,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    return SizedBox(
      width: g.width,
      height: g.barHeight,
      child: RepaintBoundary(
        // A painter takes hits by default.
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: AnimatedBuilder(
              animation: _out,
              builder: (context, _) => _paint(context, scheme, timeStyle),
            ),
          ),
        ),
      ),
    );
  }

  Widget _paint(BuildContext context, ColorScheme scheme, TextStyle style) {
    final g = widget.geometry;
    final e = _out.value;
    final total = widget.duration?.inMilliseconds ?? 0;
    final progress = total > 0
        ? (widget.position.inMilliseconds / total).clamp(0.0, 1.0)
        : 0.0;
    final skin = widget.skin;
    final look = widget.look;
    final colours = resolveSeekColors(look.colors, scheme);
    // Without travel the two bars stand in their places and fade.
    final rest = g.track(_reduce ? 0 : e);
    final out = g.track(_reduce ? 1 : e);
    final head = out.point(progress);
    final bar = CustomPaint(
      size: Size.infinite,
      painter: _ArcPainter(
        track: out,
        progress: progress,
        look: look,
        primary: colours.a,
        tertiary: colours.b,
        ring: scheme.surface,
        thumb: skin?.skin.thumb == null && _seekable,
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (e < 1)
          CustomPaint(
            painter: _HintPainter(
              track: rest,
              progress: progress,
              width: ui.lerpDouble(3, look.thickness.dp, _reduce ? 0 : e)!,
              opacity: 1 - e,
            ),
          ),
        if (e > 0)
          Opacity(
            opacity: e,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (skin == null)
                  bar
                else
                  KSeekSkinLayer(
                    style: skin,
                    state: KSeekState(
                      progress: progress,
                      width: g.width,
                      active: false,
                      seekable: _seekable,
                    ),
                    head: head,
                    // A sprite lies along the track; a round animated thumb
                    // stays upright.
                    turn: skin.skin.thumb is KSpriteThumb
                        ? out.slope(progress)
                        : 0,
                    playing: widget.playing && !widget.waiting,
                    animate: widget.animateSkin,
                    track: bar,
                  ),
                CustomPaint(
                  painter: _TimesPainter(
                    track: out,
                    shown: ((e - 0.3) / 0.7).clamp(0.0, 1.0),
                    at: widget.timeLabel(
                      _seekable ? _at(progress) : widget.position,
                    ),
                    total: total > 0
                        ? widget.timeLabel(widget.duration!)
                        : null,
                    style: style,
                    scaler: MediaQuery.textScalerOf(context),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The resting line: white and faint on the cover.
class _HintPainter extends CustomPainter {
  _HintPainter({
    required this.track,
    required this.progress,
    required this.width,
    required this.opacity,
  });

  final ArcTrack track;
  final double progress;
  final double width;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width
      ..color = Color.fromRGBO(255, 255, 255, 0.14 * opacity);
    canvas.drawPath(track.path(progress, 1), paint);
    if (progress <= 0) return;
    paint.color = Color.fromRGBO(255, 255, 255, 0.42 * opacity);
    canvas.drawPath(track.path(0, progress), paint);
  }

  @override
  bool shouldRepaint(_HintPainter old) =>
      old.track.radius != track.radius ||
      old.progress != progress ||
      old.width != width ||
      old.opacity != opacity;
}

/// The flat bar bent along [track]: rest, played part, glow and thumb.
class _ArcPainter extends CustomPainter {
  _ArcPainter({
    required this.track,
    required this.progress,
    required this.look,
    required this.primary,
    required this.tertiary,
    required this.ring,
    required this.thumb,
  });

  final ArcTrack track;
  final double progress;
  final KFlatLook look;
  final Color primary;
  final Color tertiary;
  final Color ring;

  /// The thumb of [look] is drawn (no skin brings its own).
  final bool thumb;

  @override
  void paint(Canvas canvas, Size size) {
    final glow = look.glowSigma;
    if (glow > 0) {
      canvas.saveLayer(
        seekGlowBounds(size, glow),
        seekGlowLayerPaint(glow, primary),
      );
      _body(canvas);
      canvas.restore();
    }
    _body(canvas);
  }

  void _body(Canvas canvas) {
    final thickness = look.thickness.dp;
    final paint = Paint()
      ..color = primary.withValues(alpha: 0.24)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = thickness;
    _line(canvas, paint);
    if (progress > 0) {
      paint.color = primary;
      if (look.played == KFlatPlayed.gradient) {
        paint.shader = ui.Gradient.linear(track.point(0), track.point(1), [
          primary,
          tertiary,
        ]);
      }
      // The played part is the whole line cut across at the position.
      final from = math.pi / 2 - track.start + 0.1;
      final wedge = Path()
        ..moveTo(track.centre.dx, track.centre.dy)
        ..arcTo(
          Rect.fromCircle(center: track.centre, radius: track.radius + 40),
          from,
          math.pi / 2 - track.angleOf(progress) - from,
          false,
        )
        ..close();
      canvas
        ..save()
        ..clipPath(wedge);
      _line(canvas, paint);
      canvas.restore();
      paint.shader = null;
    }
    if (!thumb) return;
    final head = track.point(progress);
    canvas
      ..save()
      ..translate(head.dx, head.dy)
      ..rotate(track.slope(progress));
    paintSeekThumb(
      canvas,
      paint..style = PaintingStyle.fill,
      thumb: look.thumb,
      x: 0,
      cy: 0,
      trackThickness: thickness,
      barHeight: flatThumbBarHeight,
      primary: primary,
      ring: ring,
    );
    canvas.restore();
  }

  /// The whole line in the look's stroke, with [paint]'s colour.
  void _line(Canvas canvas, Paint paint) {
    paint.style = PaintingStyle.stroke;
    if (look.stroke == KFlatStroke.solid) {
      canvas.drawPath(track.path(), paint);
      return;
    }
    final length = track.length;
    final pattern = FlatStrokePattern.layout(
      width: length,
      thickness: paint.strokeWidth,
      stroke: look.stroke,
      centreY: 0,
    );
    for (final element in pattern.elements) {
      if (look.stroke == KFlatStroke.dots) {
        paint.style = PaintingStyle.fill;
        canvas.drawCircle(
          track.point(element.center.dx / length),
          element.width / 2,
          paint,
        );
      } else {
        // The round caps make up half a thickness at each end.
        final cap = math.min(paint.strokeWidth, element.width) / 2;
        canvas.drawPath(
          track.path(
            (element.left + cap) / length,
            (element.right - cap) / length,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.track.radius != track.radius ||
      old.track.start != track.start ||
      old.track.centre != track.centre ||
      old.progress != progress ||
      old.look != look ||
      old.primary != primary ||
      old.tertiary != tertiary ||
      old.ring != ring ||
      old.thumb != thumb;
}

/// The played time before the start of the track and the length after its
/// end, turned with the circle.
class _TimesPainter extends CustomPainter {
  _TimesPainter({
    required this.track,
    required this.shown,
    required this.at,
    required this.total,
    required this.style,
    required this.scaler,
  });

  final ArcTrack track;
  final double shown;
  final String at;
  final String? total;
  final TextStyle style;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    if (shown <= 0) return;
    _time(canvas, at, atEnd: false);
    if (total case final total?) _time(canvas, total, atEnd: true);
  }

  void _time(Canvas canvas, String text, {required bool atEnd}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(color: style.color!.withValues(alpha: shown)),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    // They slide the last 10 in as they appear.
    final angle = track.timeAngle(atEnd: atEnd, extra: 10 * (1 - shown));
    final at = track.pointAt(angle);
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(-angle);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
    painter.dispose();
  }

  @override
  bool shouldRepaint(_TimesPainter old) =>
      old.track.radius != track.radius ||
      old.track.start != track.start ||
      old.track.centre != track.centre ||
      old.shown != shown ||
      old.at != at ||
      old.total != total ||
      old.style != style ||
      old.scaler != scaler;
}
