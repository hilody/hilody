import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';
import 'k_fast_scroll_thumb_painter.dart';

/// The picture of the thumb: fades in and out with [shown] and grows into the
/// handle while [held]. Reduced motion: both change at once.
class KFastScrollThumbFace extends StatelessWidget {
  const KFastScrollThumbFace({
    super.key,
    required this.shown,
    required this.held,
  });

  final bool shown;
  final bool held;

  /// Opacity of the resting bar.
  static const double _restAlpha = 0.55;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.fast;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: shown ? 1 : 0),
      duration: duration,
      builder: (context, v, _) => TweenAnimationBuilder<double>(
        tween: Tween(end: held ? 1 : 0),
        duration: duration,
        builder: (context, h, _) => CustomPaint(
          painter: KFastScrollThumbPainter(
            shown: v,
            held: h,
            restColor: scheme.onSurfaceVariant.withValues(alpha: _restAlpha),
            heldColor: scheme.primary,
            gripColor: scheme.onPrimary,
          ),
        ),
      ),
    );
  }
}
