import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import '../pull/k_pull_area.dart';
import '../pull/k_pull_controller.dart';
import '../pull/k_pull_scope.dart';
import 'now_playing_cover_box.dart';

/// A window lower than this has no room to pin the deck.
const double _pinnedMinHeight = 480;

/// How the phone Now Playing page is laid out: the cover's side, whether the
/// lyric line stands under it (else the card further down) and whether the
/// deck is pinned at the bottom (else it is the last block of the scrolled
/// page).
typedef NowPlayingLayout = ({double side, bool line, bool deckPinned});

/// [width] and [height] are the page's, under the top bar; [bottomInset] is
/// the bottom bar, counted here and nowhere else; [screenHeight] is the
/// window's. [below] (title to sound bar), [line] and [deck] (without the
/// bottom bar) are the fixed blocks at the current text size.
NowPlayingLayout nowPlayingLayout({
  required double width,
  required double height,
  required double bottomInset,
  required double screenHeight,
  required double below,
  required double line,
  required double deck,
}) {
  // A sum of scaled heights may land a hair under a whole dp.
  const hair = 1e-6;
  final rest =
      height -
      bottomInset -
      NowPlayingScrollPage.topGap -
      NowPlayingScrollPage.coverGap -
      below -
      deck +
      hair;
  final pinned = screenHeight >= _pinnedMinHeight;
  final withLine = math.min(
    (rest - line - NowPlayingScrollPage.lineGap).floorToDouble(),
    NowPlayingCoverBox.sideFor(width),
  );
  if (withLine >= NowPlayingCoverBox.lineMinSide) {
    return (side: withLine, line: true, deckPinned: pinned);
  }
  return (
    side: NowPlayingCoverBox.sideWithin(width, rest),
    line: false,
    deckPinned: pinned,
  );
}

/// The mobile Now Playing page: a scrolled column of cover, lyric line and the
/// rest, over a deck pinned at the bottom. The cover is the only flexible
/// piece; [nowPlayingLayout] decides its side, the line or the card, and where
/// the deck goes. Only the chosen lyric block is built. Reading the viewport
/// size to lay out is allowed only in this package.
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
    required this.reservedBelow,
    required this.cover,
    this.lineHidden = false,
    required this.line,
    required this.lineHeight,
    required this.below,
    required this.card,
    required this.deck,
    required this.deckHeight,
  });

  /// Scroll controller for the page; null uses the primary controller.
  final ScrollController? controller;

  /// Gap above the cover.
  static const double topGap = KSpace.x2;

  /// Gap between the cover and what follows it.
  static const double coverGap = KSpace.x6;

  /// Gap between [line] and [below].
  static const double lineGap = KSpace.x2;

  /// Gap between [below] and [card].
  static const double cardGap = KSpace.x5;

  /// Height of [below].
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

  /// From the title to the sound bar, [reservedBelow] high.
  final Widget below;

  /// The lyrics card, where there is no room for the [line].
  final Widget card;

  /// The bottom deck, [deckHeight] high without the bottom bar, which it pads
  /// itself. Give it a [GlobalKey]: it moves between pinned and scrolled.
  final Widget deck;
  final double deckHeight;

  /// How far outside the viewport the page stays in the semantics tree, so a
  /// screen reader reaches the card. The default (250) loses it in landscape
  /// with large text, where it starts about 330 below the fold of a screen 360
  /// high. A page that grows past this value needs a larger one: a card beyond
  /// it is lost to screen readers without an error. It only widens the
  /// semantics clip: the page is one box, laid out and painted the same
  /// whatever this is.
  static const _semanticsReach = ScrollCacheExtent.pixels(2000);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final layout = nowPlayingLayout(
        width: box.maxWidth,
        height: box.maxHeight,
        bottomInset: MediaQuery.viewPaddingOf(context).bottom,
        screenHeight: MediaQuery.sizeOf(context).height,
        below: reservedBelow,
        line: lineHeight,
        deck: deckHeight,
      );
      final hasScope = KPullScope.maybeOf(context) != null;
      Widget scrollView = CustomScrollView(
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
                const SizedBox(height: topGap),
                cover(context, layout.side),
                const SizedBox(height: coverGap),
                if (layout.line)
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
                if (!layout.line)
                  _lyrics(
                    context,
                    Column(
                      children: [
                        const SizedBox(height: cardGap),
                        card,
                      ],
                    ),
                  ),
                if (!layout.deckPinned) deck,
              ],
            ),
          ),
        ],
      );
      if (hasScope) {
        final behavior = ScrollConfiguration.of(context);
        scrollView = ScrollConfiguration(
          behavior: behavior.copyWith(
            dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
          ),
          child: scrollView,
        );
      }
      return Column(
        children: [
          Expanded(child: scrollView),
          // Pinned, the deck is outside the scroll view, so it pulls the
          // panel itself; scrolled, the page's own pull covers it.
          if (layout.deckPinned)
            KPullArea(
              onStart: () =>
                  KPullScope.maybeOf(context)?.start() ?? KPullDrag.dead,
              child: deck,
            ),
        ],
      );
    },
  );
}
