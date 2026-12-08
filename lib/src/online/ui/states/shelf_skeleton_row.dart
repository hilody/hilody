import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/browse/library_list_scaffold.dart';

/// The grey row a loading shelf draws: five cards of the width of a loaded
/// shelf card ([KLayout.shelfCard]), the same gap and side inset, the height of
/// a loaded shelf of plain cards (cover plus two text lines at the current
/// text scale) and the bottom gap a loaded shelf keeps. The loading state does
/// not know the card kinds, so a loaded shelf of tracks or albums (a third
/// line, a filled card) is taller than this row.
class ShelfSkeletonRow extends StatelessWidget {
  const ShelfSkeletonRow({super.key, this.withText = false});

  /// Draw the two text bars under each cover (else the cover only).
  final bool withText;

  static const int count = 5;

  /// Keys for tests of the rendered sizes.
  @visibleForTesting
  static const rowKey = ValueKey('online-skeleton-shelf');
  @visibleForTesting
  static const tileKey = ValueKey('online-skeleton-tile');

  @override
  Widget build(BuildContext context) {
    final width = KLayout.shelfCard(FormFactor.of(context));
    final scaler = MediaQuery.textScalerOf(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x3),
      child: SizedBox(
        key: rowKey,
        height: width + KGridCard.footerExtent(scaler),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
          itemCount: count,
          separatorBuilder: (_, _) => const KGap(KSpace.x3),
          itemBuilder: (_, _) => SizedBox(
            key: tileKey,
            width: width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: width,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: KMediaCard.coverRadius,
                    ),
                  ),
                ),
                if (withText) ...[
                  const KGap(KSpace.x2),
                  KSkeletonLine(
                    fontSize: 14,
                    widthFactor: 0.8,
                    color: scheme.surfaceContainerHighest,
                  ),
                  KSkeletonLine(
                    fontSize: 12,
                    widthFactor: 0.5,
                    color: scheme.surfaceContainerHighest,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
