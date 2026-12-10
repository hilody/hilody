import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// Sizes of the mobile thumb, in logical pixels.
abstract final class KFastScrollThumbMetrics {
  static const double hitWidth = 48;
  static const double hitHeight = 56;
  static const double restWidth = 6;
  static const double restHeight = 44;
  static const double heldWidth = 24;
  static const double heldHeight = 52;

  /// Gap between the resting bar and the edge of the hit area.
  static const double restGap = 4;
  static const double restRadius = 3;
  static const double heldRadius = 12;
}

/// Draws the thumb inside its hit area: a thin bar at rest, a `primary`
/// handle with a grip while held. [shown] (0..1) fades it; at 0 nothing is
/// drawn (the semantics node stays).
class KFastScrollThumbPainter extends CustomPainter {
  const KFastScrollThumbPainter({
    required this.shown,
    required this.held,
    required this.restColor,
    required this.heldColor,
    required this.gripColor,
  });

  final double shown;
  final double held;
  final Color restColor;
  final Color heldColor;
  final Color gripColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (shown <= 0) return;
    final w = lerpDouble(
      KFastScrollThumbMetrics.restWidth,
      KFastScrollThumbMetrics.heldWidth,
      held,
    )!;
    final h = lerpDouble(
      KFastScrollThumbMetrics.restHeight,
      KFastScrollThumbMetrics.heldHeight,
      held,
    )!;
    final gap = lerpDouble(KFastScrollThumbMetrics.restGap, 0, held)!;
    final box = Rect.fromLTWH(
      size.width - gap - w,
      (size.height - h) / 2,
      w,
      h,
    );
    final left = lerpDouble(
      KFastScrollThumbMetrics.restRadius,
      KFastScrollThumbMetrics.heldRadius,
      held,
    )!;
    final right = lerpDouble(KFastScrollThumbMetrics.restRadius, 0, held)!;
    final color = Color.lerp(restColor, heldColor, held)!;
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        box,
        topLeft: Radius.circular(left),
        bottomLeft: Radius.circular(left),
        topRight: Radius.circular(right),
        bottomRight: Radius.circular(right),
      ),
      Paint()..color = color.withValues(alpha: color.a * shown),
    );
    if (held <= 0) return;
    final grip = Paint()
      ..color = gripColor.withValues(alpha: gripColor.a * held * shown)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final dy in const [-4.0, 0.0, 4.0]) {
      canvas.drawLine(
        Offset(box.center.dx - 5, box.center.dy + dy),
        Offset(box.center.dx + 5, box.center.dy + dy),
        grip,
      );
    }
  }

  @override
  bool shouldRepaint(KFastScrollThumbPainter old) =>
      old.shown != shown ||
      old.held != held ||
      old.restColor != restColor ||
      old.heldColor != heldColor ||
      old.gripColor != gripColor;
}
