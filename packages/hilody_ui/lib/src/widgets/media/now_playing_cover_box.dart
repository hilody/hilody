import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import 'now_playing_bleed.dart';

/// The big square cover of the mobile Now Playing page: `min(420, width - 64)`
/// wide, radius 20, soft shadow. Its geometry lives here because reading the
/// width to size a layout is allowed only in this package and in `shell/`.
class NowPlayingCoverBox extends StatelessWidget {
  const NowPlayingCoverBox({
    super.key,
    required this.builder,
    this.wrapCover,
    this.heightBudget,
    this.plain = false,
  });

  /// The box alone, without corners and shadow: what [builder] draws has its
  /// own shape (the disc).
  final bool plain;

  /// The cover never shrinks below this to make room (the page scrolls
  /// instead), unless the width allows less.
  static const double minSide = 140;

  /// The lyric line stands under the cover only where the cover keeps this
  /// (the line block is 88 dp).
  static const double lineMinSide = 192;

  /// The lyrics stand under the title only where the cover keeps this.
  static const double titleLineMinSide = 200;

  /// The cover has a side for the lyrics only from this size on.
  static const double coverLyricsMinSide = 192;

  /// Widest cover.
  static const double maxSide = 420;

  /// Space kept on both sides together.
  static const double sideMargin = 64;

  /// Side of the cover in a column [width] dp wide.
  static double sideFor(double width) =>
      math.max(0, math.min(maxSide, width - sideMargin));

  /// Full Now Playing cover side for the current window width, used as a
  /// constant decode size during flights.
  static double fullDecodeSizeOf(BuildContext context, {bool bleed = false}) {
    final width = MediaQuery.sizeOf(context).width;
    return bleed ? width : sideFor(width);
  }

  /// Side of the cover in a column [width] wide when at most [heightBudget]
  /// dp of height are left for it: between [minSide] and [sideFor], following
  /// the budget, down to a whole dp, so a page that just fits has no hair to
  /// scroll. A null budget gives [sideFor].
  static double sideWithin(double width, double? heightBudget) {
    final cap = sideFor(width);
    if (heightBudget == null) return cap;
    return heightBudget.clamp(math.min(minSide, cap), cap).floorToDouble();
  }

  /// Height left for the cover, or null for no limit: the cover takes what it
  /// needs up to its cap.
  final double? heightBudget;

  /// Wraps the square including its shadow, before centering it in the page.
  final Widget Function(Widget cover)? wrapCover;

  /// Builds the cover itself at [side] dp (the box adds clipping and shadow).
  final Widget Function(BuildContext context, double side) builder;

  @override
  Widget build(BuildContext context) {
    final bleed = NowPlayingBleed.maybeOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        if (bleed != null) {
          // Edge to edge, without corners or shadow. [builder] gets the
          // width; a box lower than that crops the picture.
          final width = box.maxWidth;
          final picture = SizedBox(
            width: width,
            height: bleed.height,
            child: ClipRect(child: builder(context, width)),
          );
          return Center(child: wrapCover?.call(picture) ?? picture);
        }
        final side = sideWithin(box.maxWidth, heightBudget);
        if (plain) {
          final box = SizedBox.square(
            dimension: side,
            child: builder(context, side),
          );
          return Center(child: wrapCover?.call(box) ?? box);
        }
        final scheme = Theme.of(context).colorScheme;
        final cover = DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: KRadius.lg,
            boxShadow: [
              BoxShadow(
                color: scheme.shadow.withValues(alpha: 0.35),
                blurRadius: KSpace.x6,
                offset: const Offset(0, KSpace.x2),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: KRadius.lg,
            child: SizedBox.square(
              dimension: side,
              child: builder(context, side),
            ),
          ),
        );
        return Center(child: wrapCover?.call(cover) ?? cover);
      },
    );
  }
}
