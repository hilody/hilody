import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';

/// Lift of the row being dragged: scales up and gains a shadow over
/// [KMotion.fast]; no motion when animations are off. [color] has to be
/// opaque for a row that paints no ground of its own.
Widget kRowLift(
  BuildContext context,
  Widget child, {
  BorderRadius radius = KRadius.md,
  Color color = const Color(0x00000000),
}) {
  final instant = MediaQuery.disableAnimationsOf(context);
  return TweenAnimationBuilder<double>(
    tween: Tween(begin: instant ? 1 : 0, end: 1),
    duration: instant ? Duration.zero : KMotion.fast,
    curve: Curves.easeOut,
    builder: (context, t, child) => Transform.scale(
      scale: 1 + 0.02 * t,
      child: Material(
        color: color,
        elevation: 6 * t,
        shadowColor: Theme.of(context).colorScheme.shadow,
        shape: KShape.of(radius),
        child: child,
      ),
    ),
    child: child,
  );
}
