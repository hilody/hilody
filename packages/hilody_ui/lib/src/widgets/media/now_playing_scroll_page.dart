import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import '../pull/k_pull_area.dart';
import '../pull/k_pull_controller.dart';
import '../pull/k_pull_scope.dart';
import 'k_bottom_deck.dart';
import 'now_playing_cover_box.dart';

/// A window lower than this has no room to pin the deck.
const double _pinnedMinHeight = 480;

/// Where the lyrics stand on the phone Now Playing page.
enum NowPlayingLyricsKind {
  /// A page of the bottom deck: nothing of them in the scrolled page.
  card,

  /// The other side of the cover: nothing of them in the scrolled page, and
  /// the deck has no page for them.
  cover,

  /// The lyric line under the cover.
  under,

  /// The lyrics between the title and the seek bar.
  title,
}

/// How the phone Now Playing page is laid out: the gap over the cover, the
/// cover's side, the height of the deck's row, where the lyrics are drawn and
/// whether the deck is pinned at the bottom (else it is the last block of the
/// scrolled page).
typedef NowPlayingLayout = ({
  double gap,
  double side,
  double row,
  NowPlayingLyricsKind lyrics,
  bool deckPinned,
});

/// Heights a tall deck row wants and the least it is worth.
typedef TallRow = ({double want, double min});

/// [width] and [height] are the page's, under the top bar; [bottomInset] is
/// the bottom bar, counted here and nowhere else; [screenHeight] is the
/// window's. [below] (title to sound bar), [line] (under the cover),
/// [titleLine] (under the title) and [deck] (with its compact row, without
/// the bottom bar) are the fixed blocks at the current text size. [chosen] is
/// drawn where the cover keeps enough beside its block, else the card.
///
/// The room left is shared by the cover, the gap over it and the deck's row:
/// the row grows to [cardRow] or [blockRow] (the latter for a deck without
/// lyrics), the cover giving up to 40 for it, or stays compact where even its
/// least does not fit. With neither, the row is always compact.
NowPlayingLayout nowPlayingLayout({
  required double width,
  required double height,
  required double bottomInset,
  required double screenHeight,
  required double below,
  required double line,
  required double titleLine,
  required double deck,
  TallRow? cardRow,
  TallRow? blockRow,
  NowPlayingLyricsKind chosen = NowPlayingLyricsKind.under,
}) {
  // A sum of scaled heights may land a hair under a whole dp.
  const hair = 1e-6;
  final pinned = screenHeight >= _pinnedMinHeight;
  final compact = deck - KBottomDeck.headHeight;
  final cap = NowPlayingCoverBox.sideFor(width);

  ({double gap, double side, double row}) share(double need, TallRow? tall) {
    // Everything but the gap over the cover, the cover and the deck's row.
    final all =
        (height -
                bottomInset -
                NowPlayingScrollPage.coverGap -
                below -
                KBottomDeck.headHeight -
                need +
                hair)
            .floorToDouble();
    if (tall != null && pinned && tall.min <= KBottomDeck.maxRowHeight) {
      final give = (tall.want + 24 - (all - cap)).clamp(0.0, 40.0);
      final left = all - cap + give;
      if (left >= 16 + tall.min) {
        final gap = (left - tall.want).clamp(16.0, 40.0);
        return (
          gap: gap,
          side: (cap - give).floorToDouble(),
          row: math.min(left - gap, KBottomDeck.maxRowHeight),
        );
      }
    }
    final gap = (all - cap - compact).clamp(8.0, 24.0);
    final side = math.min(cap, all - compact - gap).floorToDouble();
    return (
      gap: gap,
      side: math.max(side, math.min(NowPlayingCoverBox.minSide, cap)),
      row: compact,
    );
  }

  final block = switch (chosen) {
    NowPlayingLyricsKind.card || NowPlayingLyricsKind.cover => null,
    NowPlayingLyricsKind.under => (line, NowPlayingCoverBox.lineMinSide),
    NowPlayingLyricsKind.title => (
      titleLine,
      NowPlayingCoverBox.titleLineMinSide,
    ),
  };
  if (block != null) {
    final (height, minSide) = block;
    final fit = share(height + NowPlayingScrollPage.lineGap, blockRow);
    if (fit.side >= minSide) {
      return (
        gap: fit.gap,
        side: fit.side,
        row: fit.row,
        lyrics: chosen,
        deckPinned: pinned,
      );
    }
  }
  final fit = share(0, cardRow);
  return (
    gap: fit.gap,
    side: fit.side,
    row: fit.row,
    lyrics:
        chosen == NowPlayingLyricsKind.cover &&
            fit.side >= NowPlayingCoverBox.coverLyricsMinSide
        ? NowPlayingLyricsKind.cover
        : NowPlayingLyricsKind.card,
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
    this.cardRow,
    this.blockRow,
  });

  /// Scroll controller for the page; null uses the primary controller.
  final ScrollController? controller;

  /// Gap between the cover and what follows it.
  static const double coverGap = KSpace.x6;

  /// Gap under [line] and above [titleLine].
  static const double lineGap = KSpace.x2;

  /// Height of [title] and [below] together.
  final double reservedBelow;

  /// The cover, given the height it may take (feed it to
  /// [NowPlayingCoverBox.heightBudget]) and the kind that is drawn.
  final Widget Function(
    BuildContext context,
    double heightBudget,
    NowPlayingLyricsKind drawn,
  )
  cover;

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

  /// The bottom deck for the kind that is drawn, with a row [row] high. It is
  /// [deckHeight] high with a compact row, without the bottom bar, which it
  /// pads itself. Give it a [GlobalKey]: it moves between pinned and scrolled.
  final Widget Function(
    BuildContext context,
    NowPlayingLyricsKind drawn,
    double row,
  )
  deck;
  final double deckHeight;

  /// What the row grows to, with and without a page of lyrics; see
  /// [nowPlayingLayout].
  final TallRow? cardRow;
  final TallRow? blockRow;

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
        // Kept while the lyrics are hidden: the cover must not move.
        cardRow: cardRow,
        blockRow: blockRow,
        chosen: lyrics,
      );
      final drawnDeck = deck(context, layout.lyrics, layout.row);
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
                SizedBox(height: layout.gap),
                cover(context, layout.side, layout.lyrics),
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
