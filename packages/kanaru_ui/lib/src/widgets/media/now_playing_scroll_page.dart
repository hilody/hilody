import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import 'now_playing_cover_box.dart';

/// The scrolling body of the mobile Now Playing page: the cover on top, then
/// the rest. The cover is the only flexible piece: it takes the height that
/// the viewport leaves after [reservedBelow], between
/// [NowPlayingCoverBox.minSide] and its cap; when even the smallest cover does
/// not fit, the page scrolls. Reading the viewport height to size a layout is
/// allowed only in this package.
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

  /// Height left for the cover in a viewport [viewportHeight] high.
  static double budgetFor(double viewportHeight, double reservedBelow) =>
      viewportHeight - topGap - coverGap - reservedBelow - air;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      child: Column(
        children: [
          const SizedBox(height: topGap),
          cover(context, budgetFor(box.maxHeight, reservedBelow)),
          const SizedBox(height: coverGap),
          below,
        ],
      ),
    ),
  );
}
