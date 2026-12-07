import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import 'now_playing_cover_box.dart';

/// The scrolling body of the mobile Now Playing page: the cover on top, then
/// the rest. The cover is the only flexible piece: it takes the height that
/// the viewport leaves after [reservedBelow], between
/// [NowPlayingCoverBox.minSide] and its cap; when even the smallest cover does
/// not fit, the page scrolls. Reading the viewport height to size a layout is
/// allowed only in this package.
///
/// A sliver viewport, not a [SingleChildScrollView]: that one moves an offset
/// outside the scroll range back to the edge whenever it lays out, so on iOS
/// every live change on the page (time, lyrics line) would snap the page
/// while it is pulled past an edge or bouncing back. The page is one box in
/// one sliver, so it is always built whole and keeps its state.
class NowPlayingScrollPage extends StatelessWidget {
  const NowPlayingScrollPage({
    super.key,
    required this.reservedBelow,
    required this.cover,
    required this.below,
  });

  /// Gap above the cover, and air kept under the block of [reservedBelow].
  static const double topGap = KSpace.x2;
  static const double air = KSpace.x4;

  /// Gap between the cover and [below].
  static const double coverGap = KSpace.x6;

  /// Height of the part of [below] that must stay on the first screen (title
  /// to button row), without [coverGap].
  final double reservedBelow;

  /// The cover, given the height it may take (feed it to
  /// [NowPlayingCoverBox.heightBudget]).
  final Widget Function(BuildContext context, double heightBudget) cover;

  /// Everything under the cover.
  final Widget below;

  /// How far outside the viewport the page stays in the semantics tree, so a
  /// screen reader reaches every card. The default (250) loses the last card
  /// on a small screen with large text and in landscape. The real page ends
  /// about 780 below the fold on a screen 320 high, with text at 200 % (the
  /// app's cap) and synced lyrics in the large size; a translation adds one
  /// line. A page that grows past this value needs a larger one: a card beyond
  /// it is lost to screen readers without an error. It only widens the
  /// semantics clip: the page is one box, laid out and painted the same
  /// whatever this is.
  static const _semanticsReach = ScrollCacheExtent.pixels(2000);

  /// Height left for the cover in a viewport [viewportHeight] high.
  static double budgetFor(double viewportHeight, double reservedBelow) =>
      viewportHeight - topGap - coverGap - reservedBelow - air;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => CustomScrollView(
      // The platform's physics as they are. Left out, a vertical
      // CustomScrollView would also take drags when the whole page fits.
      physics: const ScrollPhysics(),
      scrollCacheExtent: _semanticsReach,
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            children: [
              const SizedBox(height: topGap),
              cover(context, budgetFor(box.maxHeight, reservedBelow)),
              const SizedBox(height: coverGap),
              below,
            ],
          ),
        ),
      ],
    ),
  );
}
