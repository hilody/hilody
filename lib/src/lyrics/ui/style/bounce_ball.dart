import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/lyric_hops.dart';
import '../lyric_clock.dart';

/// The side of a picture that stands for the ball, in em.
const double _pictureSize = .46;

/// Rows may still be moving when the clock last speaks.
const Duration _settleAfter = Duration(milliseconds: 400);

/// Marks the layer the ball is drawn on (tests find it).
const Key bounceBallKey = ValueKey('bounce-ball');

/// [child], the words of a row, with the ball on them while [clock] is given.
/// The ball lies under the words; [over] puts it above them, for words with an
/// opaque marker of their own. The tree is the same with and without a ball, so
/// the words keep their state.
///
/// While the clock runs and the ball moves it is drawn on every frame, between
/// the clock's own ticks; a ball at rest asks for none.
class BounceBall extends StatefulWidget {
  const BounceBall({
    super.key,
    required this.hops,
    required this.built,
    required this.clock,
    required this.color,
    this.pill = false,
    this.over = false,
    this.skip = const {},
    this.rows,
    this.picture,
    this.row,
    required this.child,
  });

  final LyricHops hops;

  /// The elements of the rows built now, by line: the ball jumps between them.
  final Map<int, BuildContext> built;

  /// Null draws no ball.
  final ValueListenable<Duration>? clock;
  final Color color;

  /// The word being sung wears a rounded ground the ball has to clear.
  final bool pill;
  final bool over;

  /// Lines the ball cannot stand on: their words are not the ones timed.
  final Set<int> skip;

  /// Tells of rows built again, whose words may stand elsewhere.
  final Listenable? rows;

  /// Drawn in place of the dot.
  final ui.Image? picture;

  /// Line [line] of a list whose current line is [active]: the ball is drawn
  /// here only while this row holds it. Null: always here.
  final ({int line, ValueListenable<int> active})? row;
  final Widget child;

  @override
  State<BounceBall> createState() => _BounceBallState();
}

class _BounceBallState extends State<BounceBall> with TickerProviderStateMixin {
  @override
  Widget build(BuildContext context) {
    final BounceBall(:hops, :clock, :row, :over, :child) = widget;
    Widget ball(int active) => _Ball(
      key: bounceBallKey,
      hops: hops,
      active: active,
      built: widget.built,
      clock: clock!,
      color: widget.color,
      pill: widget.pill,
      skip: widget.skip,
      rows: widget.rows,
      picture: widget.picture,
      vsync: this,
    );
    final layer = Positioned.fill(
      child: RepaintBoundary(
        child: clock == null
            ? const SizedBox()
            : row == null
            ? ball(-1)
            // The rows beside the current line are not built again when the
            // ball comes to one of them.
            : ValueListenableBuilder(
                valueListenable: row.active,
                builder: (_, active, _) =>
                    ballLine(hops.lines, active) == row.line
                    ? ball(active)
                    : const SizedBox(),
              ),
      ),
    );
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: over ? [child, layer] : [layer, child],
    );
  }
}

class _Ball extends LeafRenderObjectWidget {
  const _Ball({
    super.key,
    required this.hops,
    required this.active,
    required this.built,
    required this.clock,
    required this.color,
    required this.pill,
    required this.skip,
    required this.rows,
    required this.picture,
    required this.vsync,
  });

  final TickerProvider vsync;
  final LyricHops hops;
  final int active;
  final Map<int, BuildContext> built;
  final ValueListenable<Duration> clock;
  final Color color;
  final bool pill;
  final Set<int> skip;
  final Listenable? rows;
  final ui.Image? picture;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBall(vsync)..update(this);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderBall).update(this);
}

class _RenderBall extends RenderBox {
  _RenderBall(TickerProvider vsync) {
    _ticker = vsync.createTicker((_) => _moved());
  }

  late final Ticker _ticker;
  late LyricHops _hops;
  late Map<int, BuildContext> _built;
  ValueListenable<Duration>? _clock;
  late Color _color;
  late bool _pill;
  late Set<int> _skip;
  late int _active;
  ui.Image? _picture;
  Listenable? _rows;

  /// Where the ball was last drawn; null when it was not.
  BallSpot? _painted;
  Timer? _settle;

  /// A row that is built again may have moved its words.
  void update(_Ball widget) {
    _hops = widget.hops;
    _built = widget.built;
    _color = widget.color;
    _pill = widget.pill;
    _skip = widget.skip;
    _active = widget.active;
    _picture = widget.picture;
    if (_clock != widget.clock) {
      if (attached) _clock?.removeListener(_moved);
      _clock = widget.clock;
      if (attached) _clock?.addListener(_moved);
    }
    if (_rows != widget.rows) {
      if (attached) _rows?.removeListener(_rowBuilt);
      _rows = widget.rows;
      if (attached) _rows?.addListener(_rowBuilt);
    }
    markNeedsPaint();
  }

  Duration get _now => switch (_clock!) {
    final LyricClock clock => clock.now,
    final other => other.value,
  };

  BallMotion? get _motion => _hops.motion(_now, active: _active);

  BallSpot? _spot() {
    var motion = hasSize ? _motion : null;
    if (motion == null) return null;
    // It waits on its word while the next is not yet rolled into sight.
    if (motion.to case final to? when !_inSight(to)) {
      motion = (
        from: motion.from,
        to: null,
        u: 0,
        sx: 1,
        sy: 1,
        bob: 0,
        drop: null,
        fade: motion.fade,
      );
    }
    return ballSpot(motion, _place);
  }

  bool _inSight(LyricTouch touch) {
    final place = _wordOf(touch);
    return place == null ||
        KRollRows.shows(
          place.sweep,
          Offset(place.box.center.dx, (place.top + place.baseline) / 2),
        );
  }

  /// The row built has not been laid out yet.
  void _rowBuilt() {
    markNeedsPaint();
    _settle?.cancel();
    _settle = _ticker.isActive ? null : Timer(_settleAfter, _check);
  }

  /// Repaints only if the ball would differ.
  void _check() {
    if (_spot() != _painted) markNeedsPaint();
  }

  /// Runs the ticker only while the ball is on the move.
  void _moved() {
    final motion = _motion;
    final moving =
        motion != null &&
        LyricHops.moves(motion) &&
        switch (_clock!) {
          final LyricClock clock => clock.running,
          _ => false,
        };
    if (!moving) {
      _ticker.stop();
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
    _check();
    // A pause or a seek may leave no further tick while the words under the
    // ball still roll.
    _settle?.cancel();
    _settle = _ticker.isActive ? null : Timer(_settleAfter, _check);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _clock?.addListener(_moved);
    _rows?.addListener(_rowBuilt);
  }

  @override
  void detach() {
    _clock?.removeListener(_moved);
    _rows?.removeListener(_rowBuilt);
    _ticker.stop();
    _settle?.cancel();
    super.detach();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    // Without a place yet, the next tick asks again.
    final spot = _painted = _spot();
    if (spot == null) return;
    final picture = _picture;
    final side = (picture == null ? ballSize : _pictureSize) * spot.em;
    final longest = picture == null
        ? 1
        : math.max(picture.width, picture.height);
    final width =
        side * spot.sx * (picture == null ? 1 : picture.width / longest);
    final height =
        side * spot.sy * (picture == null ? 1 : picture.height / longest);
    final box = Rect.fromLTWH(
      spot.x - width / 2,
      spot.y - height,
      width,
      height,
    ).shift(offset);
    if (picture == null) {
      context.canvas.drawOval(
        box,
        Paint()..color = _color.withValues(alpha: _color.a * spot.opacity),
      );
      return;
    }
    context.canvas.drawImageRect(
      picture,
      Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
      box,
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, spot.opacity)
        ..filterQuality = FilterQuality.medium,
    );
  }

  KSweepPlace? _wordOf(LyricTouch touch) {
    if (_skip.contains(touch.line)) return null;
    final row = _built[touch.line]?.findRenderObject();
    if (row == null || !row.attached) return null;
    return KTextSweep.placeOf(row, touch.word, pill: _pill);
  }

  /// The place of a word, in the coordinates of this layer.
  BallPlace? _place(LyricTouch touch) {
    final place = _wordOf(touch);
    if (place == null) return null;
    Offset here(double x, double y) =>
        globalToLocal(place.sweep.localToGlobal(Offset(x, y)));
    final foot = here(place.box.center.dx, place.baseline);
    return (
      x: foot.dx,
      baseline: foot.dy,
      top: here(place.box.center.dx, place.top).dy,
      em: place.size,
      high: place.high,
    );
  }
}
