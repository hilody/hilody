import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import '../../tokens/k_shape.dart';
import '../k_skeleton_line.dart';
import 'k_grid_card.dart';

/// Which card a [KShelfSkeletonTile] stands in for; it decides the frame, the
/// number of text bars and their alignment.
enum KShelfSkeletonKind {
  /// Filled card, title and two more lines (artist, `album • length`).
  song,

  /// Filled card, title and one more line.
  album,

  /// Round photo, centred title and one more line, no frame.
  artist,
}

/// Placeholder tile of a [KShelf] row that is read for the first time: the
/// frame, cover and text bars of the card it replaces in `surfaceContainerHigh`
/// tones, no shimmer, as high as the real card so the page does not jump.
/// Outside the semantics tree and not interactive.
class KShelfSkeletonTile extends StatelessWidget {
  const KShelfSkeletonTile({super.key, this.kind = KShelfSkeletonKind.song});

  final KShelfSkeletonKind kind;

  // Same text boxes as the filled / plain [KGridCard].
  static const double _filledTitle = 14;
  static const double _filledLine = 12;
  static const double _filledTitleHeight = 20 / 14;
  static const double _filledLineHeight = 16 / 12;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cover = scheme.surfaceContainerHigh;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          // As its card, whose lines are whole dp.
          final height =
              width +
              KGridCard.footerExtent(
                MediaQuery.textScalerOf(context),
                filled: kind != KShelfSkeletonKind.artist,
                detail: kind == KShelfSkeletonKind.song,
              );
          if (kind == KShelfSkeletonKind.artist) {
            return SizedBox(
              height: height,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: width,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: cover,
                        shape: const CircleBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(height: KSpace.x2),
                  const KSkeletonLine(
                    fontSize: 14,
                    widthFactor: 0.7,
                    centered: true,
                  ),
                  const KSkeletonLine(
                    fontSize: 12,
                    widthFactor: 0.45,
                    centered: true,
                  ),
                ],
              ),
            );
          }
          return SizedBox(
            height: height,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: scheme.onSurface.withValues(alpha: 0.06),
                shape: KShape.of(KRadius.sm),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  KGridCard.filledInset,
                  KGridCard.filledInset,
                  KGridCard.filledInset,
                  KSpace.x3,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox.square(
                      dimension: width - 2 * KGridCard.filledInset,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: cover,
                          borderRadius: KGridCard.filledCoverRadius,
                        ),
                      ),
                    ),
                    const SizedBox(height: KSpace.x2),
                    const Padding(
                      padding: EdgeInsets.only(left: KSpace.x2),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          KSkeletonLine(
                            fontSize: _filledTitle,
                            widthFactor: 0.7,
                            lineHeight: _filledTitleHeight,
                          ),
                          KSkeletonLine(
                            fontSize: _filledLine,
                            widthFactor: 0.45,
                            lineHeight: _filledLineHeight,
                          ),
                        ],
                      ),
                    ),
                    if (kind == KShelfSkeletonKind.song)
                      const Padding(
                        padding: EdgeInsets.only(left: KSpace.x2),
                        child: KSkeletonLine(
                          fontSize: _filledLine,
                          widthFactor: 0.45,
                          lineHeight: _filledLineHeight,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
