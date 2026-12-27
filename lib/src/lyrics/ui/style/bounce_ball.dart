import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/lyric_hops.dart';
import '../lyric_clock.dart';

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
  final Widget child;

  @override
  State<BounceBall> createState() => _BounceBallState();
}

class _BounceBallState extends State<BounceBall> with TickerProviderStateMixin {
  @override
  Widget build(BuildContext context) {
    final BounceBall(
      :hops,
      :built,
      :clock,
      :color,
      :pill,
      :over,
      :skip,
      :child,
    ) = widget;
    final layer = Positioned.fill(
      child: RepaintBoundary(
        child: clock == null
            ? const SizedBox()
            : _Ball(
                key: bounceBallKey,
                hops: hops,
                built: built,
                clock: clock,
                color: color,
                pill: pill,
                skip: skip,
                vsync: this,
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
    required this.built,
    required this.clock,
    required this.color,
    required this.pill,
    required this.skip,
    required this.vsync,
  });

  final TickerProvider vsync;
  final LyricHops hops;
  final Map<int, BuildContext> built;
  final ValueListenable<Duration> clock;
  final Color color;
  final bool pill;
  final Set<int> skip;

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

  /// The motion as last drawn; null when nothing was.
  BallMotion? _painted;

  /// A row that is built again may have moved its words.
  void update(_Ball widget) {
    _hops = widget.hops;
    _built = widget.built;
    _color = widget.color;
    _pill = widget.pill;
    _skip = widget.skip;
    if (_clock != widget.clock) {
      if (attached) _clock?.removeListener(_moved);
      _clock = widget.clock;
      if (attached) _clock?.addListener(_moved);
    }
    markNeedsPaint();
  }

  Duration get _now => switch (_clock!) {
    final LyricClock clock => clock.now,
    final other => other.value,
  };

  /// Repaints only if the ball would differ, and runs the ticker only while
  /// it is on the move.
  void _moved() {
    final motion = _hops.motion(_now);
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
    if (motion != _painted) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _clock?.addListener(_moved);
  }

  @override
  void detach() {
    _clock?.removeListener(_moved);
    _ticker.stop();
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
    final motion = _hops.motion(_now);
    final spot = motion == null ? null : ballSpot(motion, _place);
    // Without a place yet, the next tick asks again.
    _painted = spot == null ? null : motion;
    if (spot == null) return;
    final width = ballSize * spot.em * spot.sx;
    final height = ballSize * spot.em * spot.sy;
    context.canvas.drawOval(
      Rect.fromLTWH(
        spot.x - width / 2,
        spot.y - height,
        width,
        height,
      ).shift(offset),
      Paint()..color = _color.withValues(alpha: _color.a * spot.opacity),
    );
  }

  /// The place of a word, in the coordinates of this layer.
  BallPlace? _place(LyricTouch touch) {
    if (_skip.contains(touch.line)) return null;
    final row = _built[touch.line]?.findRenderObject();
    if (row == null || !row.attached) return null;
    final place = KTextSweep.placeOf(row, touch.word, pill: _pill);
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
