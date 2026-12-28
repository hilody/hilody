import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter/physics.dart';

import '../../tokens/k_panel_feel.dart';

abstract interface class KPullDrag {
  static final KPullDrag dead = _Drag(null, 0, 0, 0, null, null);
  bool get alive;

  /// Positive goes up. Returns the signed distance actually travelled.
  double update(double dp);
  void end(double dpPerSecond);
  void cancel();
}

class KPullController {
  KPullController({
    required this.animation,
    required double Function(int) dpPerStep,
  }) : _step = dpPerStep;
  final AnimationController animation;
  final double Function(int) _step;
  _Drag? _drag;
  double get value => animation.value;
  bool get dragging => _drag != null;
  bool get settled => !dragging && !animation.isAnimating;

  KPullDrag dragStart({
    required int origin,
    required int limit,
    required void Function(int, double) onRelease,
    required VoidCallback onCancel,
    int? min,
    int? max,
  }) {
    if (dragging) return KPullDrag.dead;
    animation.stop();
    return _drag = _Drag(
      this,
      origin,
      min ?? (origin - 1).clamp(0, limit),
      max ?? (origin + 1).clamp(0, limit),
      onRelease,
      onCancel,
    );
  }

  static int snap({
    required int origin,
    required double movedDp,
    required double dpPerSecond,
    required int min,
    required int max,
  }) {
    final direction = dpPerSecond.abs() >= KPanelFeel.commitFling
        ? dpPerSecond.sign
        : movedDp.abs() >= KPanelFeel.commitDistance
        ? movedDp.sign
        : 0;
    return (origin + direction.toInt()).clamp(min, max);
  }

  void interrupt() {
    _drag = null;
    animation.stop();
  }

  /// The same bounded spring as [settle], for transitions driven by a route.
  Simulation simulationTo(
    double target, {
    double dpPerSecond = 0,
    SpringDescription? spring,
  }) => _simulationTo(target, dpPerSecond, spring ?? KPanelFeel.openClose);

  _Arrival _simulationTo(
    double target,
    double dpPerSecond,
    SpringDescription spring,
  ) {
    final start = value;
    final index = start < target ? start.floor() : start.ceil() - 1;
    final scale = _step(math.max(0, index));
    return _Arrival(spring, start, target, dpPerSecond / scale, scale);
  }

  Future<double?> settle(
    int target, {
    double dpPerSecond = 0,
    bool animate = true,
    SpringDescription? spring,
  }) async {
    interrupt();
    final start = value;
    if (!animate || start == target) {
      animation.value = target.toDouble();
      return 0;
    }
    final simulation = _simulationTo(
      target.toDouble(),
      dpPerSecond,
      spring ?? KPanelFeel.openClose,
    );
    try {
      await animation.animateWith(simulation).orCancel;
      return simulation.speed;
    } on TickerCanceled {
      return null;
    }
  }

  /// Stops any active drag or settle animation.
  ///
  /// Because this calls [animation.stop], dispose this controller before
  /// disposing [animation].
  void dispose() => interrupt();
}

class _Drag implements KPullDrag {
  _Drag(this.owner, this.origin, this.min, this.max, this.release, this.abort);
  final KPullController? owner;
  final int origin, min, max;
  final void Function(int, double)? release;
  final VoidCallback? abort;
  double moved = 0;
  @override
  bool get alive => owner?._drag == this;
  @override
  double update(double dp) {
    if (!alive) return 0;
    final c = owner!;
    var x = c.value;
    var rest = dp;
    while (rest != 0) {
      final up = rest > 0;
      if (up ? x >= max : x <= min) break;
      final index = up ? x.floor() : x.ceil() - 1;
      final scale = c._step(index);
      final edge = (up ? index + 1 : index).toDouble();
      final available = (edge - x) * scale;
      if (rest.abs() < available.abs()) {
        x += rest / scale;
        rest = 0;
      } else {
        x = edge;
        rest -= available;
      }
    }
    moved += dp - rest;
    c.animation.value = x;
    return dp - rest;
  }

  @override
  void end(double dpPerSecond) {
    if (!alive) return;
    owner!._drag = null;
    release!(
      KPullController.snap(
        origin: origin,
        movedDp: moved,
        dpPerSecond: dpPerSecond,
        min: min,
        max: max,
      ),
      dpPerSecond,
    );
  }

  @override
  void cancel() {
    if (!alive) return;
    owner!._drag = null;
    abort!();
  }
}

class _Arrival extends Simulation {
  _Arrival(
    SpringDescription spring,
    this.start,
    this.target,
    double velocity,
    this.scale,
  ) : inner = SpringSimulation(spring, start, target, velocity);
  final SpringSimulation inner;
  final double start, target, scale;
  double? speed;
  @override
  double x(double time) {
    final raw = inner.x(time);
    if (speed != null ||
        (target - raw) * (target - start).sign * scale <=
            KPanelFeel.arriveTolerance) {
      speed ??= inner.dx(time) * scale;
      return target;
    }
    return raw.clamp(
      start < target ? start.floorToDouble() : target,
      start < target ? target : start.ceilToDouble(),
    );
  }

  @override
  double dx(double time) => inner.dx(time);
  @override
  bool isDone(double time) {
    x(time);
    return speed != null;
  }
}
