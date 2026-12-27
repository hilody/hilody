import 'dart:math' as math;

import 'package:flutter/painting.dart' show EdgeInsets;
import 'package:flutter/physics.dart';

import '../../tokens/k_motion.dart';

/// The screen edge a floating pill stands at.
enum KPillSide { left, right }

/// Sizes of the pill, in logical px.
abstract final class KPillGeometry {
  static const double height = 56;
  static const double cover = 48;
  static const double action = 48;

  /// Before the cover and after the last button.
  static const double end = 4;

  /// From the left and right screen edge.
  static const double sideMargin = 16;

  /// From the top inset and from whatever stands below.
  static const double gap = 8;

  /// Width of the tucked pill, half of it past the edge (the safe one, clear
  /// of a side navigation bar or a notch).
  static const double tuckedWidth = height;

  /// What a tucked pill adds to its touch area, towards the page, so 48 of it
  /// can be hit while 28 show.
  static const double tuckedReach = 20;

  static double width(int actions) =>
      end + cover + end + action * actions + end;
}

/// Unlike `num.clamp`, holds [top] when there is no room at all.
double pillClampY(double y, double top, double bottom) =>
    bottom < top ? top : math.min(math.max(y, top), bottom);

/// Highest and lowest top of the pill: under the top inset, above [floor] (a
/// block the page put at its bottom) and above the bottom inset (keyboard or
/// system bar).
({double top, double bottom}) pillRange({
  required double areaHeight,
  required EdgeInsets padding,
  required double keyboard,
  double? floor,
}) {
  final base = areaHeight - math.max(keyboard, padding.bottom);
  return (
    top: padding.top + KPillGeometry.gap,
    bottom:
        math.min(floor ?? base, base) -
        KPillGeometry.height -
        KPillGeometry.gap,
  );
}

/// Left of the pill at rest.
double pillRestX({
  required KPillSide side,
  required bool tucked,
  required double width,
  required double areaWidth,
  required EdgeInsets padding,
}) {
  final left = side == KPillSide.left;
  if (tucked) {
    const half = KPillGeometry.tuckedWidth / 2;
    return left ? padding.left - half : areaWidth - padding.right - half;
  }
  return left
      ? KPillGeometry.sideMargin + padding.left
      : areaWidth - width - KPillGeometry.sideMargin - padding.right;
}

/// Where a released drag goes. [start] is the left of the pill at touch down,
/// [x] and [y] its place now; [side] is the edge it stood at.
({KPillSide side, double y, bool tucked}) pillRelease({
  required KPillSide side,
  required double start,
  required double x,
  required double y,
  required double width,
  required double vx,
  required double vy,
  required double areaWidth,
  required EdgeInsets padding,
  required double top,
  required double bottom,
}) {
  final minX = KPillGeometry.sideMargin + padding.left;
  final maxX = areaWidth - KPillGeometry.sideMargin - padding.right;
  final left = side == KPillSide.left;
  final pushedLeft = minX - x >= KPillFeel.tuckPush;
  final pushedRight = x + width - maxX >= KPillFeel.tuckPush;
  // A flick tucks only a drag that began at the edge it flicks at: a throw
  // from mid screen just reaches the edge.
  final flick =
      vx.abs() > KPillFeel.flickSpeed &&
      vx.abs() > vy.abs() &&
      (left ? vx < 0 : vx > 0) &&
      (left ? start <= minX : start + width >= maxX);
  final landing = pillClampY(y + vy * KPillFeel.throwSeconds, top, bottom);
  if (pushedLeft || pushedRight || flick) {
    return (
      side: flick ? side : (pushedLeft ? KPillSide.left : KPillSide.right),
      y: landing,
      tucked: true,
    );
  }
  final centre = x + width / 2 + vx * KPillFeel.throwSeconds;
  return (
    side: centre < areaWidth / 2 ? KPillSide.left : KPillSide.right,
    y: landing,
    tucked: false,
  );
}

/// Three springs (x, y, width) on one clock: [x] returns the time itself, so
/// an unbounded controller drives all three, and [redirect] can aim them
/// elsewhere without restarting it.
class PillSpring extends Simulation {
  PillSpring({
    required ({double x, double y, double width}) from,
    required ({double x, double y, double width}) to,
    double vx = 0,
    double vy = 0,
  }) {
    _aim(0, from, to, vx, vy, 0);
  }

  late SpringSimulation _x;
  late SpringSimulation _y;
  late SpringSimulation _width;
  late double _since;

  void _aim(
    double time,
    ({double x, double y, double width}) from,
    ({double x, double y, double width}) to,
    double vx,
    double vy,
    double vWidth,
  ) {
    _since = time;
    _x = _spring(from.x, to.x, vx);
    _y = _spring(from.y, to.y, vy);
    _width = _spring(from.width, to.width, vWidth);
  }

  /// Heads for [to] from where it is at [time], at the speed it has there
  /// unless [vx] or [vy] say otherwise.
  void redirect(
    double time,
    ({double x, double y, double width}) to, {
    double? vx,
    double? vy,
  }) {
    final t = time - _since;
    _aim(time, at(time), to, vx ?? _x.dx(t), vy ?? _y.dx(t), _width.dx(t));
  }

  static SpringSimulation _spring(double from, double to, double velocity) =>
      SpringSimulation(
        KSpring.gentle,
        from,
        to,
        velocity,
        snapToEnd: true,
        tolerance: const Tolerance(distance: 0.4, velocity: 4),
      );

  ({double x, double y, double width}) at(double time) {
    final t = time - _since;
    return (x: _x.x(t), y: _y.x(t), width: _width.x(t));
  }

  @override
  double x(double time) => time;

  @override
  double dx(double time) => 1;

  @override
  bool isDone(double time) {
    final t = time - _since;
    return _x.isDone(t) && _y.isDone(t) && _width.isDone(t);
  }
}
