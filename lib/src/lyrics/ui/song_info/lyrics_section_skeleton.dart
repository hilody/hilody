import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Loading look of the lyrics group: a source bar and three text bars. Hidden
/// from screen readers.
class LyricsSectionSkeleton extends StatelessWidget {
  const LyricsSectionSkeleton({super.key});

  static const _widths = [0.5, 0.9, 0.7, 0.8];

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsets.all(KSpace.x4),
      child: Column(
        spacing: KSpace.x3,
        children: [
          for (final w in _widths) KSkeletonLine(fontSize: 14, widthFactor: w),
        ],
      ),
    ),
  );
}
