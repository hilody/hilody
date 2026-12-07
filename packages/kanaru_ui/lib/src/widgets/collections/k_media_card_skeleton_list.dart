import 'package:material_ui/material_ui.dart';

import 'k_media_card.dart';

/// Loading look of a list of [KMediaCard] rows: skeleton cards, as many as
/// fill the height the list gets below its [header] (`ceil(height left /
/// extentOf)`, the header measured by layout), not scrollable. Needs a
/// bounded height (a list body always has one). In an unbounded parent it
/// draws [unboundedCount] rows. Hidden from semantics. [horizontalPadding] is
/// the side space the real list uses; [roundCover] draws circles for round
/// photos (artists). With [rowCount] it draws that many rows in a plain column
/// instead (for a page that scrolls as a whole); the [header] then sits outside
/// the side padding, as in the filled-height mode.
class KMediaCardSkeletonList extends StatelessWidget {
  const KMediaCardSkeletonList({
    super.key,
    this.horizontalPadding = 0,
    this.roundCover = false,
    this.header,
    this.rowCount,
    this.numbered = false,
  }) : assert(rowCount == null || rowCount >= 0);

  /// A fixed number of rows instead of filling the height: for a skeleton
  /// inside a page that scrolls as a whole (drawn as a plain column).
  final int? rowCount;

  /// The real list is numbered: each skeleton row has no number yet
  /// (`position: 0`), so in the column style it draws an empty number column
  /// in place of the cover block, like the loaded rows.
  final bool numbered;

  final double horizontalPadding;
  final bool roundCover;

  /// Content the real list draws above its rows (a note), so the rows sit at
  /// the same y while loading and loaded. It brings its own padding.
  final Widget? header;

  /// Rows drawn when the parent gives no height limit.
  static const int unboundedCount = 8;

  @override
  Widget build(BuildContext context) {
    final extent = KMediaCard.extentOf(MediaQuery.textScalerOf(context));
    final count = rowCount;
    if (count != null) {
      // A fixed count is plain rows (no nested scroll view), so a page that
      // scrolls as a whole keeps a single scrollable.
      return ExcludeSemantics(
        child: Column(
          children: [
            ?header,
            Padding(
              padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
              child: Column(
                children: [
                  for (var i = 0; i < count; i++)
                    SizedBox(
                      height: extent,
                      child: KMediaCard(
                        title: '',
                        loading: true,
                        position: numbered ? 0 : null,
                        circleLeading: roundCover,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bounded = constraints.hasBoundedHeight;
          Widget rows(int count) => SliverFixedExtentList(
            itemExtent: extent,
            delegate: SliverChildBuilderDelegate(
              (context, i) => KMediaCard(
                title: '',
                loading: true,
                position: numbered ? 0 : null,
                circleLeading: roundCover,
              ),
              childCount: count,
            ),
          );
          return CustomScrollView(
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            shrinkWrap: !bounded,
            slivers: [
              if (header != null) SliverToBoxAdapter(child: header),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                // The height still free after the header sliver, measured.
                sliver: bounded
                    ? SliverLayoutBuilder(
                        builder: (context, sliver) =>
                            rows((sliver.remainingPaintExtent / extent).ceil()),
                      )
                    : rows(unboundedCount),
              ),
            ],
          );
        },
      ),
    );
  }
}
