import 'package:material_ui/material_ui.dart';

import '../tokens/k_icon_size.dart';

/// A running ring for work with no known length: a still arc when
/// animations are off. [label] is what a screen reader says for it; without
/// one the ring is decoration next to text that already says it.
class KSpinner extends StatelessWidget {
  const KSpinner({
    super.key,
    this.size = KIconSize.sm,
    this.color,
    this.label,
    this.strokeWidth = 2,
  });

  final double size;

  /// Null is the theme's progress colour.
  final Color? color;
  final String? label;
  final double strokeWidth;

  /// Share of the ring drawn when animations are off.
  static const double stillFill = 0.3;

  @override
  Widget build(BuildContext context) {
    // Always hidden: a still ring would be read as "30".
    final ring = ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        // reuse-ok: raw-progress: KSpinner itself
        child: CircularProgressIndicator(
          strokeWidth: strokeWidth,
          value: MediaQuery.disableAnimationsOf(context) ? stillFill : null,
          color: color,
        ),
      ),
    );
    final text = label;
    return text == null ? ring : Semantics(label: text, child: ring);
  }
}
