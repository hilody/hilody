import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import '../pull/k_pull_scope.dart';
import 'now_playing_cover_box.dart';

/// The scrolling body of the mobile Now Playing page: the header, cover and
/// the rest. The cover is the only flexible piece: it takes the height that
/// the viewport leaves after the fixed blocks, between
/// [NowPlayingCoverBox.minSide] (less what the page gives up) and its cap.
///
/// With the [line] under the cover, the page scrolls only when the button
/// row is cut. If the cover cannot keep [NowPlayingCoverBox.lineMinSide],
/// the [card] goes below the buttons instead, reached by scrolling.
/// Only the visible mode is built. Reading the viewport
/// height to size a layout is allowed only in this package.
///
/// A sliver viewport, not a [SingleChildScrollView]: that one moves an offset
/// outside the scroll range back to the edge whenever it lays out, so on iOS
/// every live change on the page (time, lyrics line) would snap the page
/// while it is pulled past an edge or bouncing back. The page is one box in
/// one sliver, so it is always built whole and keeps its state.
class NowPlayingScrollPage extends StatelessWidget {
  const NowPlayingScrollPage({
    super.key,
    this.controller,
    this.header,
    required this.reservedBelow,
    this.belowFoldTail = 0,
    required this.cover,
    this.lineHidden = false,
    required this.line,
    required this.lineHeight,
    required this.below,
    required this.card,
  });

  /// Scroll controller for the page; null uses the primary controller.
  final ScrollController? controller;

  /// Scrolls above the cover. Its height still counts against the first
  /// screen even after the header has scrolled out of view.
  final PreferredSizeWidget? header;

  /// Height at the end of [below] allowed to cross the fold. Keep at least
  /// [foldPeek] visible so the user can discover the rest.
  final double belowFoldTail;
  static const double foldPeek = KSpace.x2;

  static double _allowance(double tail) =>
      tail == 0 ? 0 : air + (tail - foldPeek).clamp(0.0, tail);

  /// Gap above the cover, and air kept under the last block.
  static const double topGap = KSpace.x2;
  static const double air = KSpace.x4;

  /// Gap between the cover and what follows it.
  static const double coverGap = KSpace.x6;

  /// Gap between [line] and [below].
  static const double lineGap = KSpace.x2;

  /// Gap between [below] and [card].
  static const double cardGap = KSpace.x5;

  /// Height of [below] (title to button row).
  final double reservedBelow;

  /// The cover, given the height it may take (feed it to
  /// [NowPlayingCoverBox.heightBudget]).
  final Widget Function(BuildContext context, double heightBudget) cover;

  /// The lyric line under the cover, in a box of exactly [lineHeight].
  final Widget line;
  final double lineHeight;

  /// Collapse only the lyrics and gap. Keep the full cover budget calculation.
  final bool lineHidden;

  // Animate the fraction only. Changes to the child's own size, including
  // text scaling and live card updates during a bounce, must stay immediate.
  Widget _lyrics(BuildContext context, Widget child) =>
      TweenAnimationBuilder<double>(
        tween: Tween(end: lineHidden ? 0.0 : 1.0),
        duration: lineHidden && !MediaQuery.disableAnimationsOf(context)
            ? KMotion.normal
            : Duration.zero,
        curve: KMotion.emphasized,
        child: child,
        builder: (_, fraction, content) {
          if (fraction == 0) return const SizedBox.shrink();
          return ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: fraction,
              child: IgnorePointer(
                ignoring: lineHidden,
                child: ExcludeSemantics(excluding: lineHidden, child: content),
              ),
            ),
          );
        },
      );

  /// From the title to the button row, [reservedBelow] high.
  final Widget below;

  /// The lyrics card, where there is no room for the [line].
  final Widget card;

  /// How far outside the viewport the page stays in the semantics tree, so a
  /// screen reader reaches the card. The default (250) loses it in landscape
  /// with large text, where it starts about 330 below the fold of a screen 360
  /// high. A page that grows past this value needs a larger one: a card beyond
  /// it is lost to screen readers without an error. It only widens the
  /// semantics clip: the page is one box, laid out and painted the same
  /// whatever this is.
  static const _semanticsReach = ScrollCacheExtent.pixels(2000);

  /// Height left for the cover in a viewport [viewportHeight] high, without
  /// the lyric line.
  static double budgetFor(double viewportHeight, double reservedBelow) =>
      viewportHeight - topGap - coverGap - reservedBelow - air;

  /// The same with a lyric line [lineHeight] high, or null where the cover
  /// would get too small and the card takes its place.
  static double? lineBudgetFor(
    double viewportHeight,
    double reservedBelow,
    double lineHeight, {
    double width = double.infinity,
    double tail = 0,
  }) {
    final budget =
        budgetFor(viewportHeight, reservedBelow) -
        lineHeight -
        lineGap +
        _allowance(tail);
    final side = NowPlayingCoverBox.sideWithin(width, budget);
    return side >= NowPlayingCoverBox.lineMinSide ? budget : null;
  }

  /// For a cut under one dp, give up one dp of cover if possible.
  /// At the minimum cover size, scroll only the cut after spending all air.
  static ({double side, double bottomAir}) layoutWithLine(
    double width,
    double budget,
    double tail,
  ) {
    var side = NowPlayingCoverBox.sideWithin(width, budget);
    var overflow = side - budget + _allowance(tail);
    if (overflow > air && overflow < air + 1) {
      if (side - 1 < NowPlayingCoverBox.lineMinSide) {
        return (side: side, bottomAir: 0);
      }
      side--;
      overflow--;
    }
    return (
      side: side,
      bottomAir: overflow > air ? air : (air - overflow).clamp(0.0, air),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final headerHeight = header?.preferredSize.height ?? 0;
      final height = box.maxHeight - headerHeight;
      final withLine = lineBudgetFor(
        height,
        reservedBelow,
        lineHeight,
        width: box.maxWidth,
        tail: belowFoldTail,
      );
      final layout = withLine == null
          ? null
          : layoutWithLine(box.maxWidth, withLine, belowFoldTail);
      final hasScope = KPullScope.maybeOf(context) != null;
      final scrollView = CustomScrollView(
        controller: controller,
        // With a pull scope the list always accepts drags so fitting pages can
        // hand downward pulls over. Without one, keep the platform physics as
        // they are so a fitting page does not take drags.
        physics: hasScope
            ? const AlwaysScrollableScrollPhysics(parent: ScrollPhysics())
            : const ScrollPhysics(),
        scrollCacheExtent: _semanticsReach,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                if (header != null)
                  SizedBox(height: headerHeight, child: header),
                const SizedBox(height: topGap),
                cover(
                  context,
                  layout?.side ?? budgetFor(height, reservedBelow),
                ),
                const SizedBox(height: coverGap),
                if (withLine != null)
                  _lyrics(
                    context,
                    Column(
                      children: [
                        // Tight: a new line lays out and paints in here alone.
                        SizedBox(
                          height: lineHeight,
                          width: double.infinity,
                          child: RepaintBoundary(child: line),
                        ),
                        const SizedBox(height: lineGap),
                      ],
                    ),
                  ),
                // The key keeps its state when the line gives way to the card
                // or comes back.
                KeyedSubtree(key: const ValueKey('below'), child: below),
                if (withLine == null)
                  _lyrics(
                    context,
                    Column(
                      children: [
                        const SizedBox(height: cardGap),
                        card,
                      ],
                    ),
                  ),
                SizedBox(height: layout?.bottomAir ?? air),
              ],
            ),
          ),
        ],
      );
      if (!hasScope) return scrollView;
      final behavior = ScrollConfiguration.of(context);
      return ScrollConfiguration(
        behavior: behavior.copyWith(
          dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
        ),
        child: scrollView,
      );
    },
  );
}
