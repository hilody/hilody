import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'arc_geometry.dart';
import 'flat_stroke_pattern.dart';
import 'k_seek_band.dart' show seekCancelUpDistance;
import 'k_seek_skin.dart';
import 'k_seek_skin_layer.dart';
import 'k_seek_state.dart';
import 'k_seek_time_bubble.dart';
import 'seek_colors.dart';
import 'seek_drag_tracker.dart';
import 'seek_focus_tracker.dart';
import 'seek_glow.dart';
import 'seek_look.dart';
import 'seek_thumb_painter.dart';

/// How long the bar stays out after a new song or play.
const Duration arcShowHold = Duration(seconds: 3);

/// How long it stays out after the finger lifts.
const Duration arcTouchHold = Duration(milliseconds: 1400);

const Duration _travelOut = Duration(milliseconds: 250);
const Duration _travelBack = Duration(milliseconds: 400);

/// The widest a painted time may be: it stands 34 past an end of the track,
/// where a round thumb reaches 8.
const double _timeWidth = 50;

/// The flat seek bar bent along the lower edge of a round cover
/// ([geometry]), in a box as wide as the cover and [ArcGeometry.barHeight]
/// tall, laid over the cover's top left corner.
///
/// At rest it is a thin light line on the cover with the played part marked.
/// A touch, a new [track] or play brings it out: it moves past the edge,
/// grows to the thickness of [look] and shows the two times at its ends;
/// [onOut] tells the page how far out it is. It goes back [arcShowHold] after
/// coming out, [arcTouchHold] after the finger lifts, never under a finger.
/// Reduced motion cross fades between the two places instead.
///
/// Only the band of [arcBandHalf] around the drawn track takes a pointer, and
/// lets it through to what lies under: a tap does not seek, a drag along the
/// track seeks on release, a drag across it is left to the others. Left/Right
/// seek by [keyStep] while it has focus.
class KArcSeekBar extends StatefulWidget {
  const KArcSeekBar({
    super.key,
    required this.geometry,
    required this.position,
    required this.duration,
    required this.onSeek,
    required this.timeLabel,
    this.length,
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

  /// Shown as the end time while [duration] is null; never makes the bar
  /// seekable.
  final Duration? length;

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

  /// Every finger on the band: the bar stays out under any of them.
  final _fingers = <int>{};

  /// The first of them, the one that can drag.
  int? _finger;
  Offset _down = Offset.zero;

  /// The track as it stood at the press: the whole drag is measured against it,
  /// so a finger that holds still keeps its time while the bar travels.
  late ArcTrack _downArc;
  Object? _downTrack;
  bool _cancelled = false;

  final _drag = SeekDragTracker();
  final _node = FocusNode();
  late final _focus = SeekFocusTracker(_focusChanged);
  Duration? _scrubbed;

  bool get _seekable =>
      widget.enabled && (widget.duration?.inMilliseconds ?? 0) > 0;

  bool get _keyboard => _focus.keyboardFocus(dragging: _drag.dragging);

  /// The drawn track.
  ArcTrack get _track =>
      widget.geometry.track(_reduce ? (_wantOut ? 1 : 0) : _out.value);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(KArcSeekBar old) {
    super.didUpdateWidget(old);
    final newTrack = widget.track != old.track;
    if (newTrack || !_seekable) _drag.drop();
    final started = widget.playing && !old.playing;
    // The first song to arrive is not a change of song.
    if (started || (newTrack && old.track != null && widget.track != null)) {
      // Not while building: [KArcSeekBar.onOut] may rebuild the page.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _show(arcShowHold);
      });
      WidgetsBinding.instance.scheduleFrame();
    }
    if (_scrubbed != null && !_drag.dragging) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reportScrub();
      });
    }
  }

  @override
  void dispose() {
    _back?.cancel();
    final onScrub = widget.onScrub;
    if (_scrubbed != null && onScrub != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onScrub(null));
    }
    _focus.dispose();
    _node.dispose();
    _out.dispose();
    super.dispose();
  }

  void _reportOut() {
    final value = _reduce ? (_wantOut ? 1.0 : 0.0) : _out.value;
    if (value == _reported) return;
    _reported = value;
    widget.onOut?.call(value);
  }

  /// Brings the bar out and, unless something holds it, sends it back after
  /// [hold].
  void _show(Duration hold) {
    _back?.cancel();
    _back = null;
    if (!_wantOut) {
      setState(() => _wantOut = true);
      _out.forward();
      _reportOut();
    }
    if (_fingers.isNotEmpty || _keyboard) return;
    _back = Timer(hold, () {
      _back = null;
      setState(() => _wantOut = false);
      _out.reverse();
      _reportOut();
    });
  }

  void _focusChanged() {
    if (!mounted) return;
    setState(() {});
    if (_keyboard) {
      _show(arcTouchHold);
    } else if (_wantOut && _back == null && _fingers.isEmpty) {
      _show(arcTouchHold);
    }
  }

  Duration _at(double fraction) => Duration(
    milliseconds: (widget.duration!.inMilliseconds * fraction).round(),
  );

  void _reportScrub() {
    final drag = _drag.fraction;
    final now = drag == null || _drag.cancelling || !_seekable
        ? null
        : _at(drag);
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
    _show(arcShowHold);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final direction = _focus.arrowKey(event);
    if (direction == null || !_seekable) return KeyEventResult.ignored;
    _seekBy(widget.keyStep * direction);
    return KeyEventResult.handled;
  }

  void _pointer(PointerEvent event) {
    // A bar that left the tree still gets the rest of its finger's events.
    if (!mounted) return;
    if (event is PointerDownEvent) {
      _fingers.add(event.pointer);
      if (_finger != null) return _show(arcTouchHold);
      _finger = event.pointer;
      _down = event.localPosition;
      // Before [_show], which moves the track at once with reduced motion.
      _downArc = _track;
      _downTrack = widget.track;
      _cancelled = false;
      _focus.pointerDown();
      _show(arcTouchHold);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _fingers.remove(event.pointer);
      if (event.pointer == _finger) {
        _finger = null;
        _cancelled = event is PointerCancelEvent;
      }
      _show(arcTouchHold);
    }
  }

  /// How far [p] went up from the press: into the circle and up the screen,
  /// the smaller of the two. Either alone also grows on a way along the bar
  /// (nearer the centre on a level line from the high end, higher on the
  /// screen along the track), and that must not cancel.
  double _lift(Offset p) {
    final centre = widget.geometry.centre;
    final inward = (_down - centre).distance - (p - centre).distance;
    return math.min(inward, _down.dy - p.dy);
  }

  void _dragStart(DragStartDetails d) {
    // The track changed between the press and the drag: not this one's time.
    if (!_seekable || widget.track != _downTrack) return;
    _drag.start(
      fraction: _downArc.fractionAt(d.localPosition),
      track: widget.track,
      // The tracker measures a way up as origin minus y.
      originY: 0,
      globalY: -_lift(d.localPosition),
      cancelUp: widget.cancelLabel == null ? null : seekCancelUpDistance,
    );
    widget.onSeekStart?.call();
    setState(() {});
    _reportScrub();
  }

  void _dragUpdate(DragUpdateDetails d) {
    if (!_drag.dragging) return;
    _drag.update(
      fraction: _downArc.fractionAt(d.localPosition),
      globalY: -_lift(d.localPosition),
    );
    setState(() {});
    _reportScrub();
  }

  void _endDrag({required bool commit}) {
    final wasSeeking = _drag.seeking;
    final (:seekTo, :ended) = _drag.end(
      commit: commit && _seekable,
      track: widget.track,
    );
    if (wasSeeking) setState(() {});
    _reportScrub();
    if (seekTo != null) widget.onSeek(_at(seekTo));
    if (ended) widget.onSeekEnd?.call();
  }

  /// Whether a move of [delta] from the press runs along the track there.
  bool _runsAlong(Offset delta) {
    final angle = _downArc.slope(_downArc.fractionAt(_down));
    final along = Offset(math.cos(angle), math.sin(angle));
    return (delta.dx * along.dx + delta.dy * along.dy).abs() >=
        (delta.dx * along.dy - delta.dy * along.dx).abs();
  }

  Map<Type, GestureRecognizerFactory> _gestures(BuildContext context) {
    final settings = MediaQuery.maybeGestureSettingsOf(context);
    return {
      // Takes the tap so it does not fall to the cover; the press already
      // brought the bar out.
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
        _AlongDragRecognizer:
            GestureRecognizerFactoryWithHandlers<_AlongDragRecognizer>(
              _AlongDragRecognizer.new,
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
        child: Stack(
          children: [
            Positioned.fill(
              // A painter takes hits by default; only the band may.
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: AnimatedBuilder(
                    animation: _out,
                    builder: (context, _) => _paint(context, scheme, timeStyle),
                  ),
                ),
              ),
            ),
            // The slider a screen reader finds: the strip of the cover the
            // track rests in. It ends at the cover's foot: the page's buttons
            // and lyrics stand below it, under the bar that is out.
            Positioned(
              left: 0,
              right: 0,
              top: g.edgeAt(g.width) - arcBandHalf,
              bottom: g.barHeight - g.coverHeight,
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
            Positioned.fill(
              child: _BandHit(
                onBand: (p) => _track.onBand(p),
                onPointer: _pointer,
                child: RawGestureDetector(
                  behavior: HitTestBehavior.opaque,
                  gestures: _gestures(context),
                  excludeFromSemantics: true,
                ),
              ),
            ),
            if (_drag.fraction case final at?)
              AnimatedBuilder(
                animation: _out,
                builder: (context, _) => _bubble(at),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(double fraction) {
    final point = _track.point(fraction);
    return Positioned(
      left: 0,
      right: 0,
      top: point.dy - arcBandHalf,
      child: IgnorePointer(
        child: KSeekTimeBubble(
          state: KSeekState(
            progress: fraction,
            width: widget.geometry.width,
            active: true,
            seekable: _seekable,
            dragging: true,
            cancelling: _drag.cancelling,
            pointerFraction: fraction,
          ),
          duration: widget.duration,
          label: widget.timeLabel,
          cancelLabel: widget.cancelLabel,
          centreX: point.dx,
          child: const SizedBox(width: double.infinity),
        ),
      ),
    );
  }

  Widget _paint(BuildContext context, ColorScheme scheme, TextStyle style) {
    final g = widget.geometry;
    final e = _out.value;
    final total = widget.duration?.inMilliseconds ?? 0;
    final real = total > 0
        ? (widget.position.inMilliseconds / total).clamp(0.0, 1.0)
        : 0.0;
    final drag = _drag.fraction;
    final progress = drag != null && !_drag.cancelling ? drag : real;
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
                      active: drag != null,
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
                    total: switch (total > 0
                        ? widget.duration
                        : widget.length) {
                      final length? => widget.timeLabel(length),
                      null => null,
                    },
                    style: style,
                    scaler: MediaQuery.textScalerOf(context),
                  ),
                ),
              ],
            ),
          ),
        if (_keyboard) CustomPaint(painter: _RingPainter(out, scheme.primary)),
      ],
    );
  }
}

/// Takes pointers on the band only, and lets them through to what lies under.
class _BandHit extends SingleChildRenderObjectWidget {
  const _BandHit({
    required this.onBand,
    required this.onPointer,
    required Widget super.child,
  });

  final bool Function(Offset local) onBand;
  final void Function(PointerEvent event) onPointer;

  @override
  _RenderBandHit createRenderObject(BuildContext context) =>
      _RenderBandHit(onBand, onPointer);

  @override
  void updateRenderObject(BuildContext context, _RenderBandHit renderObject) {
    renderObject
      ..onBand = onBand
      ..onPointer = onPointer;
  }
}

class _RenderBandHit extends RenderProxyBox {
  _RenderBandHit(this.onBand, this.onPointer);

  bool Function(Offset local) onBand;
  void Function(PointerEvent event) onPointer;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position) || !onBand(position)) return false;
    hitTestChildren(result, position: position);
    result.add(BoxHitTestEntry(this, position));
    return false;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) =>
      onPointer(event);
}

/// A drag that is taken only when it starts out along the track, decided
/// before any other recognizer reaches its own slop.
class _AlongDragRecognizer extends PanGestureRecognizer {
  late bool Function(Offset delta) runsAlong;

  /// Whether no finger is on the band yet.
  late bool Function() isFree;

  Offset _origin = Offset.zero;
  bool _decided = false;

  /// Only [handleEvent] accepts: the inherited pan adds up the whole way of the
  /// finger, so one that trembles in place would get there.
  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => false;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      isFree() && event is PointerDownEvent && super.isPointerAllowed(event);

  /// The inherited one rejects the finger already being followed.
  @override
  void handleNonAllowedPointer(PointerDownEvent event) {}

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _origin = event.position;
    _decided = false;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (!_decided && event is PointerMoveEvent) {
      final delta = event.position - _origin;
      // The full slop, so a wobbling tap stays a tap. The band is first on the
      // pointer's route, so this still decides ahead of the drags under it.
      if (delta.distance > computeHitSlop(event.kind, gestureSettings)) {
        _decided = true;
        if (runsAlong(delta)) {
          resolve(GestureDisposition.accepted);
        } else {
          resolve(GestureDisposition.rejected);
          stopTrackingPointer(event.pointer);
          return;
        }
      }
    }
    super.handleEvent(event);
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
    paint.color = Color.fromRGBO(255, 255, 255, 0.85 * opacity);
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
    _time(canvas, size, at, atEnd: false);
    if (total case final total?) _time(canvas, size, total, atEnd: true);
  }

  void _time(Canvas canvas, Size size, String text, {required bool atEnd}) {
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
    // Long or large text is scaled down, and more while it slides in from
    // near a side of the screen.
    final reach =
        (painter.width * math.cos(angle).abs() +
            painter.height * math.sin(angle).abs()) /
        2;
    final room = math.max(0.0, math.min(at.dx, size.width - at.dx));
    final fit = math.min(
      1.0,
      math.min(_timeWidth / painter.width, room / reach),
    );
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(-angle)
      ..scale(fit);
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

/// The keyboard focus ring: the outline of the touch band.
class _RingPainter extends CustomPainter {
  _RingPainter(this.track, this.colour);

  final ArcTrack track;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    const half = arcBandHalf;
    final from = math.pi / 2 - track.start;
    final sweep = track.start - track.end;
    Rect circle(Offset centre, double r) =>
        Rect.fromCircle(center: centre, radius: r);
    final path = Path()
      ..addArc(circle(track.centre, track.radius + half), from, sweep)
      ..arcTo(circle(track.point(1), half), from + sweep, -math.pi, false)
      ..arcTo(
        circle(track.centre, track.radius - half),
        from + sweep,
        -sweep,
        false,
      )
      ..arcTo(circle(track.point(0), half), from + math.pi, -math.pi, false)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = colour,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.track.radius != track.radius ||
      old.track.start != track.start ||
      old.colour != colour;
}
