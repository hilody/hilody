import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../layout/large_text.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_space.dart';
import '../fast_scroll/k_fast_scroll_target.dart';

/// Sliver grid whose column count follows the width: as many columns as fit
/// tiles of at least [mobileMinTileWidth] (mobile shell) or
/// [desktopMinTileWidth] (desktop shell), which then share the room evenly.
///
/// With [maxTileWidth] the rule is the other way round: the fewest columns
/// whose tiles are at most that wide (album grid), and the minimums are not
/// needed.
///
/// A tile is `tileWidth * tileAspect + footerExtent` tall: a square cover
/// (aspect 1) plus the text below it. The caller adds its text scale to
/// [footerExtent].
class KCollectionGrid extends StatelessWidget {
  const KCollectionGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.mobileMinTileWidth,
    this.desktopMinTileWidth,
    this.maxTileWidth,
    this.onLayout,
    this.fastScrollTarget,
    this.tileAspect = 1,
    this.footerExtent = 0,
    this.widenForBigText = true,
    this.spacing = KSpace.x3,
    this.padding = const EdgeInsets.symmetric(horizontal: KSpace.x4),
  }) : assert(
         maxTileWidth != null ||
             (mobileMinTileWidth != null && desktopMinTileWidth != null),
         'give maxTileWidth or both minimum widths',
       );

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double? mobileMinTileWidth;
  final double? desktopMinTileWidth;

  /// Widest a tile may be; wins over the minimums when set.
  final double? maxTileWidth;

  /// Called after each layout with the first and last index built (cache
  /// extent included), for grids that load their items a page at a time.
  final void Function(int first, int last)? onLayout;

  /// Told the column count and row step after each layout, for a
  /// `KFastScroller` over this grid. Null: nothing is reported.
  final KFastScrollTargetController? fastScrollTarget;
  final double tileAspect;
  final double footerExtent;

  /// Tile widths grow by [KLayout.bigTextCardFactor] from `kBigTextScale`
  /// (grids of `KGridCard`).
  final bool widenForBigText;
  final double spacing;
  final EdgeInsets padding;

  /// Columns that fit [width] for tiles of at least [minTileWidth].
  @visibleForTesting
  static int columnsFor(double width, double minTileWidth, double spacing) {
    if (width <= 0) return 1;
    return math.max(1, ((width + spacing) / (minTileWidth + spacing)).floor());
  }

  /// Fewest columns that keep tiles of [width] at most [maxTileWidth] wide.
  @visibleForTesting
  static int columnsForMax(double width, double maxTileWidth, double spacing) {
    if (width <= 0) return 1;
    return math.max(1, ((width + spacing) / (maxTileWidth + spacing)).ceil());
  }

  @override
  Widget build(BuildContext context) {
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final inner = constraints.crossAxisExtent - padding.horizontal;
        final factor =
            widenForBigText && isBigText(MediaQuery.textScalerOf(context))
            ? KLayout.bigTextCardFactor
            : 1.0;
        final max = maxTileWidth == null ? null : maxTileWidth! * factor;
        final columns = max != null
            ? columnsForMax(inner, max, spacing)
            : columnsFor(
                inner,
                (mobile ? mobileMinTileWidth : desktopMinTileWidth)! * factor,
                spacing,
              );
        final tileWidth = math.max(
          0.0,
          (inner - spacing * (columns - 1)) / columns,
        );
        final mainAxisExtent = tileWidth * tileAspect + footerExtent;
        fastScrollTarget?.report(
          columns: columns,
          step: mainAxisExtent + spacing,
          leading: padding.top,
          crossLeading: padding.left,
          cellWidth: tileWidth,
          crossSpacing: spacing,
          itemCount: itemCount,
        );
        return SliverPadding(
          padding: padding,
          sliver: SliverGrid(
            delegate: _RangeDelegate(itemBuilder, itemCount, onLayout),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: spacing,
              crossAxisSpacing: spacing,
              mainAxisExtent: mainAxisExtent,
            ),
          ),
        );
      },
    );
  }
}

/// Builds tiles lazily and reports the range it built after each layout.
class _RangeDelegate extends SliverChildBuilderDelegate {
  _RangeDelegate(super.builder, int count, this.onLayout)
    : super(childCount: count, addAutomaticKeepAlives: false);

  final void Function(int first, int last)? onLayout;

  @override
  void didFinishLayout(int firstIndex, int lastIndex) =>
      onLayout?.call(firstIndex, lastIndex);
}
