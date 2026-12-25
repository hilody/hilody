import 'package:material_ui/material_ui.dart';

/// Flat 3 dp progress line, shown only: at the foot of the lyrics screen of a
/// phone held sideways. [value] is
/// 0..1 (clamped); it has no animation of its own because the position
/// stream already ticks.
class KProgressLine extends StatelessWidget {
  const KProgressLine({super.key, required this.value});

  static const double height = 3;

  final double value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fraction = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: ColoredBox(
          color: scheme.surfaceContainerHighest,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: fraction,
              heightFactor: 1,
              child: ColoredBox(color: scheme.primary),
            ),
          ),
        ),
      ),
    );
  }
}
