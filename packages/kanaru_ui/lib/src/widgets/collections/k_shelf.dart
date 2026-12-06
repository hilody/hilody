import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import 'k_see_all_title.dart';
import 'shelf_drag_row.dart';

/// Titled row of fixed-width items that scrolls sideways (touch swipe, mouse
/// drag, Shift + wheel; no scroll buttons). The title row ends with a `›` that
/// opens the full list ([onSeeAll], with [seeAllTooltip] and [seeAllLabel]);
/// without it the title is plain.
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
  final EdgeInsetsGeometry padding;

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
      SizedBox(
        height: height,
        child: ShelfDragRow(
          itemCount: itemCount,
          itemBuilder: itemBuilder,
          itemWidth: itemWidth,
          padding: padding,
        ),
      ),
    ],
  );
}
