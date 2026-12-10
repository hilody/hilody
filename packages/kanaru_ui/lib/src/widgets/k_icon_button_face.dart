import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../tokens/k_icon_size.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';

/// Diameter of the busy shape that replaces a glyph: a fixed
/// [KIconSize.lg], but never wider than the button (glyph plus horizontal
/// [padding]).
double busyShapeDiameter(
  double size, [
  EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
    horizontal: KSpace.x2,
  ),
]) => math.min(
  KIconSize.lg,
  size + padding.resolve(TextDirection.ltr).horizontal,
);

/// Gap between a busy shape and its focus ring.
const double busyRingGap = 3;

/// What a `KIconButton` draws: the glyph under a focus ring box. The box is
/// always in the tree; [ring] only sets its border colour (transparent when
/// null), so a focus change repaints and never relayouts. The glyph's own
/// semantics are dropped: the button's node carries the label.
class KIconButtonFace extends StatelessWidget {
  const KIconButtonFace({
    super.key,
    this.icon,
    this.child,
    required this.size,
    required this.color,
    this.ring,
    this.circle = false,
    this.fill,
    this.busy = false,
    this.busyShape = 0,
  });

  final IconData? icon;

  /// Custom glyph, drawn with [size] and [color] as `IconTheme`.
  final Widget? child;
  final double size;
  final Color color;

  /// Ring colour while the button shows keyboard focus.
  final Color? ring;

  /// A round 40 dp target ([KIconButtonShape.circle]) instead of the bare
  /// glyph box; [fill] is its press layer.
  final bool circle;
  final Color? fill;

  /// A round ring outside a busy shape ([busyShapeDiameter]); the
  /// layout size stays that of the plain box.
  final bool busy;

  /// Diameter of the busy shape ([busyShapeDiameter]).
  final double busyShape;

  @override
  Widget build(BuildContext context) {
    final glyph = ExcludeSemantics(
      child: child != null
          ? IconTheme(
              data: IconThemeData(size: size, color: color),
              child: child!,
            )
          : Icon(icon, size: size, color: color),
    );
    final border = Border.all(width: 2, color: ring ?? const Color(0x00000000));
    if (circle) {
      return DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: fill,
          border: border,
        ),
        child: SizedBox.square(
          dimension: circleTarget,
          child: Center(child: glyph),
        ),
      );
    }
    if (busy) {
      final out = (busyShape + 2 * busyRingGap - size) / 2;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          glyph,
          Positioned(
            left: -out,
            top: -out,
            right: -out,
            bottom: -out,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: border,
                ),
              ),
            ),
          ),
        ],
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: KRadius.sm, border: border),
      child: glyph,
    );
  }

  /// Width and height of the round target, ring included.
  static const double circleTarget = 40;
}
