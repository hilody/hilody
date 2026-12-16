import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart'
    show ValueListenable, visibleForTesting;
import 'package:material_ui/material_ui.dart';

import 'k_secondary_tab.dart' show kSecondaryUnderline;

/// The one underline of [KSecondaryTabBar]: slides and resizes between the
/// marks of the two tabs around `position`. It repaints from `position` only,
/// reading the marks' boxes at paint time, so a drag rebuilds nothing.
class KSecondaryTabUnderline extends StatelessWidget {
  const KSecondaryTabUnderline({
    super.key,
    required this.position,
    required this.markKeys,
    required this.paintKey,
  });

  final ValueListenable<double> position;
  final List<GlobalKey> markKeys;

  /// Key of the painted box: marks are measured relative to it.
  final GlobalKey paintKey;

  /// The underline's x range at fractional [p], or null while a mark is not
  /// laid out. [origin] is the box the x range is relative to.
  @visibleForTesting
  static (double, double)? rangeAt(
    double p,
    List<GlobalKey> markKeys,
    RenderBox origin,
  ) {
    if (markKeys.isEmpty) return null;
    final clamped = p.clamp(0.0, markKeys.length - 1.0);
    final lo = clamped.floor();
    final hi = clamped.ceil();
    final a = _span(markKeys[lo], origin);
    final b = _span(markKeys[hi], origin);
    if (a == null || b == null) return null;
    final t = clamped - lo;
    return (lerpDouble(a.$1, b.$1, t)!, lerpDouble(a.$2, b.$2, t)!);
  }

  static (double, double)? _span(GlobalKey key, RenderBox origin) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    final left = box.localToGlobal(Offset.zero, ancestor: origin).dx;
    return (left, left + box.size.width);
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      key: paintKey,
      painter: _Painter(
        position,
        markKeys,
        paintKey,
        Theme.of(context).colorScheme.primary,
      ),
      size: const Size.fromHeight(kSecondaryUnderline),
    );
  }
}

class _Painter extends CustomPainter {
  _Painter(this.position, this.markKeys, this.paintKey, this.color)
    : super(repaint: position);

  final ValueListenable<double> position;
  final List<GlobalKey> markKeys;
  final GlobalKey paintKey;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final origin = paintKey.currentContext?.findRenderObject();
    if (origin is! RenderBox) return;
    final range = KSecondaryTabUnderline.rangeAt(
      position.value,
      markKeys,
      origin,
    );
    if (range == null) return;
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        range.$1,
        0,
        range.$2,
        size.height,
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_Painter old) =>
      old.color != color ||
      old.markKeys != markKeys ||
      old.position != position;
}
