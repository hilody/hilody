import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Loading look of the info body: six grey bars of different lengths. Hidden
/// from screen readers.
class SongInfoSkeleton extends StatelessWidget {
  const SongInfoSkeleton({super.key});

  static const int bars = 6;

  static const _widths = [0.9, 0.6, 0.75, 0.5, 0.8, 0.4];

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    // On a low window at a large text size the last bars are cut, not an
    // overflow.
    child: ClipRect(
      child: OverflowBox(
        alignment: Alignment.topCenter,
        maxHeight: double.infinity,
        child: Padding(
          padding: const EdgeInsets.all(KSpace.x4),
          child: Column(
            spacing: KSpace.x4,
            children: [
              for (final w in _widths)
                KSkeletonLine(fontSize: 16, widthFactor: w),
            ],
          ),
        ),
      ),
    ),
  );
}
