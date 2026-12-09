import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import 'k_see_all_title.dart';
import 'k_shelf_skeleton.dart';
import 'shelf_drag_row.dart';

/// Titled row of fixed-width items that scrolls sideways (touch swipe, mouse
/// drag, Shift + wheel; no scroll buttons). The title row ends with a `›` that
/// opens the full list ([onSeeAll], with [seeAllTooltip] and [seeAllLabel]);
/// without it the title is plain.
///
/// [below] sits between the title and the row (filter chips). While [loading]
/// the row shows six placeholder tiles ([skeletonKind] picks the card)
/// instead of items. A finished row with no item and an [emptyText] shows that
/// one line in place of the row; without [emptyText] the row stays blank at
/// its [height], so the page does not jump.
class KShelf extends StatelessWidget {
  const KShelf({
    super.key,
    required this.title,
    required this.itemCount,
    required this.itemBuilder,
    required this.itemWidth,
    required this.height,
    this.onSeeAll,
    this.seeAllTooltip,
    this.seeAllLabel,
    this.below,
    this.loading = false,
    this.skeletonKind = KShelfSkeletonKind.song,
    this.emptyText,
    this.padding = const EdgeInsets.symmetric(horizontal: KSpace.x4),
  }) : assert(
         onSeeAll == null || seeAllTooltip != null,
         'a see-all button needs a tooltip',
       );

  final String title;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double itemWidth;

  /// Height of the item row (the caller includes its text scale).
  final double height;
  final VoidCallback? onSeeAll;

  /// Tooltip of the `›` button, for example "See all". Required with
  /// [onSeeAll].
  final String? seeAllTooltip;

  /// Screen-reader text of the `›` button, for example "See all: Albums".
  final String? seeAllLabel;

  /// Shown under the title, above the row.
  final Widget? below;

  /// First read running: placeholder tiles, [itemCount] is ignored.
  final bool loading;

  /// The card the placeholder tiles stand in for.
  final KShelfSkeletonKind skeletonKind;

  /// The line of a finished empty shelf.
  final String? emptyText;
  final EdgeInsetsGeometry padding;

  /// Placeholder tiles drawn while [loading].
  static const int skeletonCount = 6;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: padding,
        child: KSeeAllTitle(
          text: title,
          onSeeAll: onSeeAll,
          seeAllTooltip: seeAllTooltip,
          seeAllLabel: seeAllLabel,
        ),
      ),
      if (below != null) Padding(padding: padding, child: below),
      if (!loading && itemCount == 0 && emptyText != null)
        Padding(
          padding: padding.add(const EdgeInsets.symmetric(vertical: KSpace.x2)),
          child: Text(
            emptyText!,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        )
      else
        SizedBox(
          height: height,
          child: ShelfDragRow(
            itemCount: loading ? skeletonCount : itemCount,
            itemBuilder: loading
                ? (_, _) => KShelfSkeletonTile(kind: skeletonKind)
                : itemBuilder,
            itemWidth: itemWidth,
            padding: padding,
          ),
        ),
    ],
  );
}
