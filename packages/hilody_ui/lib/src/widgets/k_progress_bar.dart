import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';

/// A progress bar, 4 dp thick unless [thickness] says otherwise: [value] from 0 to 1, or
/// null while the total is unknown. [error] paints the bar in the error colour
/// (the work stopped). [semanticLabel] names it for screen readers, which also
/// hear the value. Without [semanticLabel] the text next to the bar names the
/// work, and only the value is read.
///
/// With reduced motion a changing [value] jumps; an unknown total shows a
/// still, partly filled bar instead of the running one. An unknown total that
/// stopped with [error] is also still: nothing is running any more.
class KProgressBar extends StatelessWidget {
  const KProgressBar({
    super.key,
    this.value,
    this.error = false,
    this.semanticLabel,
    this.thickness = height,
  }) : assert(value == null || (value >= 0 && value <= 1));

  final double? value;
  final bool error;
  final String? semanticLabel;
  final double thickness;

  /// Fill of the still bar shown for an unknown total under reduced motion.
  static const double stillFill = 0.3;

  static const double height = 4;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final v = value;
    final still =
        MediaQuery.disableAnimationsOf(context) || (error && v == null);
    final shown = v ?? (still ? stillFill : null);
    // reuse-ok: raw-progress: KProgressBar itself
    Widget indicator(double? fill) => LinearProgressIndicator(
      value: fill,
      minHeight: thickness,
      borderRadius: BorderRadius.circular(thickness / 2),
      backgroundColor: scheme.secondaryContainer,
      color: error ? scheme.error : scheme.primary,
    );
    final bar = still || shown == null
        ? indicator(shown)
        : TweenAnimationBuilder<double>(
            tween: Tween(end: shown),
            duration: KMotion.normal,
            curve: Curves.linear,
            builder: (context, t, _) => indicator(t),
          );
    return Semantics(
      label: semanticLabel,
      value: v == null ? null : '${(v * 100).round()}%',
      container: semanticLabel != null,
      child: ExcludeSemantics(child: bar),
    );
  }
}
