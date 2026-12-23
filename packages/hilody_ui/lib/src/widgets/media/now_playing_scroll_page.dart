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

/// Where the lyrics stand on the phone Now Playing page.
enum NowPlayingLyricsKind {
  /// A page of the bottom deck: nothing of them in the scrolled page.
  card,

  /// The lyric line under the cover.
  under,

  /// The lyrics between the title and the seek bar.
  title,
}

/// How the phone Now Playing page is laid out: the cover's side, where the
/// lyrics are drawn and whether the deck is pinned at the bottom (else it is
/// the last block of the scrolled page).
typedef NowPlayingLayout = ({
  double side,
  NowPlayingLyricsKind lyrics,
  bool deckPinned,
});

/// [width] and [height] are the page's, under the top bar; [bottomInset] is
/// the bottom bar, counted here and nowhere else; [screenHeight] is the
/// window's. [below] (title to sound bar), [line] (under the cover),
/// [titleLine] (under the title) and [deck] (without the bottom bar) are the
/// fixed blocks at the current text size. [chosen] is
/// drawn where the cover keeps enough beside its block, else the card.
NowPlayingLayout nowPlayingLayout({
  required double width,
  required double height,
  required double bottomInset,
  required double screenHeight,
  required double below,
  required double line,
  required double titleLine,
  required double deck,
  NowPlayingLyricsKind chosen = NowPlayingLyricsKind.under,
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
  final block = switch (chosen) {
    NowPlayingLyricsKind.card => null,
    NowPlayingLyricsKind.under => (line, NowPlayingCoverBox.lineMinSide),
    NowPlayingLyricsKind.title => (
      titleLine,
      NowPlayingCoverBox.titleLineMinSide,
    ),
  };
  if (block != null) {
    final (height, minSide) = block;
    final side = math.min(
      (rest - height - NowPlayingScrollPage.lineGap).floorToDouble(),
      NowPlayingCoverBox.sideFor(width),
    );
    if (side >= minSide) {
      return (side: side, lyrics: chosen, deckPinned: pinned);
    }
  }
  return (
    side: NowPlayingCoverBox.sideWithin(width, rest),
    lyrics: NowPlayingLyricsKind.card,
    deckPinned: pinned,
  );
}

/// The mobile Now Playing page: a scrolled column of cover, lyric line and the
/// rest, over a deck pinned at the bottom. The cover is the only flexible
/// piece; [nowPlayingLayout] decides its side, where the lyrics are drawn and
/// where the deck goes. Reading the viewport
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
    this.lyrics = NowPlayingLyricsKind.under,
    required this.line,
    required this.lineHeight,
    this.title = const SizedBox.shrink(),
    this.titleLine = const SizedBox.shrink(),
    this.titleLineHeight = 0,
    required this.below,
    required this.deck,
    required this.deckHeight,
  });

  /// Scroll controller for the page; null uses the primary controller.
  final ScrollController? controller;

  /// Gap above the cover.
  static const double topGap = KSpace.x2;

  /// Gap between the cover and what follows it.
  static const double coverGap = KSpace.x6;

  /// Gap under [line] and above [titleLine].
  static const double lineGap = KSpace.x2;

  /// Height of [title] and [below] together.
  final double reservedBelow;

  /// The cover, given the height it may take (feed it to
  /// [NowPlayingCoverBox.heightBudget]).
  final Widget Function(BuildContext context, double heightBudget) cover;

  /// The kind the user chose.
  final NowPlayingLyricsKind lyrics;

  /// The lyric line under the cover, in a box of exactly [lineHeight].
  final Widget line;
  final double lineHeight;

  /// Collapse only the lyrics and gap. Keep the full cover budget calculation.
  final bool lineHidden;

  Widget _block(
    BuildContext context,
    Widget child,
    double height, {
    bool gapAbove = false,
  }) => _lyrics(
    context,
    Column(
      children: [
        if (gapAbove) const SizedBox(height: lineGap),
        // Tight: a new line lays out and paints in here alone.
        SizedBox(
          height: height,
          width: double.infinity,
          child: RepaintBoundary(child: child),
        ),
        if (!gapAbove) const SizedBox(height: lineGap),
      ],
    ),
  );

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

  /// The title block, under the cover or its line.
  final Widget title;

  /// The lyrics under the title, in a box of exactly [titleLineHeight].
  final Widget titleLine;
  final double titleLineHeight;

  /// From the seek bar to the sound bar.
  final Widget below;

  /// The bottom deck for the kind that is drawn, [deckHeight] high without the
  /// bottom bar, which it pads itself. Give it a [GlobalKey]: it moves between
  /// pinned and scrolled.
  final Widget Function(BuildContext context, NowPlayingLyricsKind drawn) deck;
  final double deckHeight;

  /// How far outside the viewport the page stays in the semantics tree, so a
  /// screen reader reaches its end. The default (250) loses it in landscape
  /// with large text, where a block can start about 330 below the fold of a
  /// screen 360 high. A page that grows past this value needs a larger one: a
  /// block beyond it is lost to screen readers without an error. It only widens the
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
        titleLine: titleLineHeight,
        deck: deckHeight,
        chosen: lyrics,
      );
      final drawnDeck = deck(context, layout.lyrics);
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
                if (layout.lyrics == NowPlayingLyricsKind.under)
                  _block(context, line, lineHeight),
                // The keys keep their state when a block goes or comes back.
                KeyedSubtree(key: const ValueKey('title'), child: title),
                if (layout.lyrics == NowPlayingLyricsKind.title)
                  _block(context, titleLine, titleLineHeight, gapAbove: true),
                KeyedSubtree(key: const ValueKey('below'), child: below),
                if (!layout.deckPinned) drawnDeck,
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
              child: drawnDeck,
            ),
        ],
      );
    },
  );
}
