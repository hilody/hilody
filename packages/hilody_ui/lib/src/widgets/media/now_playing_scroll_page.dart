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
import 'now_playing_arc_layout.dart';
import 'now_playing_arc_stack.dart';
import 'now_playing_bleed.dart';
import 'now_playing_cover_box.dart';
import 'now_playing_side_layout.dart';
import 'now_playing_turntable_layout.dart';
import 'turntable_geometry.dart';

/// How much of the window's height a picture grown past the square cover's
/// place takes at most.
const double _pictureMaxShare = 0.63;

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

/// The pieces of the turntable; [NowPlayingScrollPage] places them. [below]
/// is the page's block under the title without the seek band, [seekBand] what
/// that band would have taken, and [stage] fills the stage, below a
/// [NowPlayingBleed] as high as it.
class NowPlayingTurntableParts {
  const NowPlayingTurntableParts({
    required this.below,
    required this.seekBand,
    required this.stage,
  });

  final Widget below;
  final double seekBand;
  final Widget Function(
    BuildContext context,
    TurntableGeometry geometry,
    NowPlayingLyricsKind drawn,
  )
  stage;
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

  /// The height of the full-bleed picture from the top of the screen; 0 for
  /// the rounded square. With [arc] the height of the cover's box.
  double picture,

  /// Where the pieces of the round cover stand; null for the other kinds.
  NowPlayingArcPlace? arc,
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
/// The full-bleed picture reaches as far down as the square cover's place. In
/// a window too wide for the cover to follow, it grows towards a square, to
/// [_pictureMaxShare] of the window's height at most, taking free height and
/// the deck row's extra, never what the blocks under it need.
///
/// The room left is shared by the cover, the gap over it and the deck's row:
/// the row grows to [cardRow] or [blockRow] (the latter for a deck without
/// lyrics), the cover giving up to 40 for it, or stays compact where even its
/// least does not fit. With neither, the row is always compact.
///
/// Over a square cover a tall row leaves at least [tallGap]. Under the round
/// cover the row with the page of lyrics is worth [roundMin], when given,
/// instead of the least of [cardRow].
///
/// With [arc] (and [bleed]: an upright window) the round cover is tried first
/// (see [nowPlayingArcLayout]); where it does not fit the page is laid out as
/// above. Its lyrics block is [titleLine] high, whatever [chosen] says of
/// under the cover or under the title.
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
  double tallGap = 16,
  double? roundMin,
  NowPlayingLyricsKind chosen = NowPlayingLyricsKind.under,
  bool bleed = false,
  double topInset = 0,
  NowPlayingArcNeeds? arc,
}) {
  if (arc != null && bleed) {
    final round = nowPlayingArcLayout(
      width: width,
      height: height + topInset,
      topInset: topInset,
      bottomInset: bottomInset,
      screenHeight: screenHeight,
      block: titleLine,
      deck: deck,
      needs: arc,
      cardRow: cardRow,
      blockRow: blockRow,
      roundMin: roundMin,
      chosen: chosen,
    );
    if (round != null) return round;
  }
  // A sum of scaled heights may land a hair under a whole dp.
  const hair = 1e-6;
  final pinned = screenHeight >= nowPlayingPinnedMinHeight;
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
    final grows =
        tall != null && pinned && tall.min <= KBottomDeck.maxRowHeight;
    if (bleed) {
      // The picture starts at the top of the screen: no gap to grow, all the
      // free height is the row's.
      const gap = NowPlayingScrollPage.lineGap;
      if (grows) {
        final give = (tall.want + gap - (all - cap)).clamp(0.0, 40.0);
        final left = all - cap + give;
        if (left >= gap + tall.min) {
          return (
            gap: gap,
            side: (cap - give).floorToDouble(),
            row: math.min(left - gap, KBottomDeck.maxRowHeight),
          );
        }
      }
      final side = math.min(cap, all - compact - gap).floorToDouble();
      return (
        gap: gap,
        side: math.max(side, math.min(NowPlayingCoverBox.minSide, cap)),
        row: compact,
      );
    }
    if (grows) {
      final give = (tall.want + 24 - (all - cap)).clamp(0.0, 40.0);
      final left = all - cap + give;
      if (left >= tallGap + tall.min) {
        final gap = (left - tall.want).clamp(tallGap, 40.0);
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

  // [need] is the height of the lyrics block the page draws, with its gap.
  ({double picture, double row}) covered(
    ({double gap, double side, double row}) fit,
    double need,
    TallRow? tall,
  ) {
    if (!bleed) return (picture: 0, row: fit.row);
    // Ends 8 above the first text under it, which stands where the square
    // cover would put it.
    var picture = math
        .min(
          width,
          topInset +
              fit.gap +
              fit.side +
              NowPlayingScrollPage.coverGap -
              NowPlayingScrollPage.lineGap,
        )
        .floorToDouble();
    var row = fit.row;
    if (width > NowPlayingCoverBox.maxSide + NowPlayingCoverBox.sideMargin) {
      // What is left with every block under it and a compact row in place.
      final room =
          (topInset +
                  height -
                  bottomInset -
                  NowPlayingScrollPage.lineGap -
                  need -
                  below -
                  deck +
                  hair)
              .floorToDouble();
      final grown = [
        width,
        screenHeight * _pictureMaxShare,
        room,
      ].reduce(math.min).floorToDouble();
      if (grown > picture) {
        picture = grown;
        final free = room - grown + compact;
        if (free < row) {
          row = tall != null && free >= tall.min ? free : compact;
        }
      }
    }
    return (picture: picture, row: row);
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
    final need = height + NowPlayingScrollPage.lineGap;
    final fit = share(need, blockRow);
    if (fit.side >= minSide) {
      final drawn = covered(fit, need, blockRow);
      return (
        gap: fit.gap,
        side: fit.side,
        row: drawn.row,
        lyrics: chosen,
        deckPinned: pinned,
        picture: drawn.picture,
        arc: null,
      );
    }
  }
  final fit = share(0, cardRow);
  final drawn = covered(fit, 0, cardRow);
  return (
    gap: fit.gap,
    side: fit.side,
    row: drawn.row,
    lyrics:
        chosen == NowPlayingLyricsKind.cover &&
            fit.side >= NowPlayingCoverBox.coverLyricsMinSide
        ? NowPlayingLyricsKind.cover
        : NowPlayingLyricsKind.card,
    deckPinned: pinned,
    picture: drawn.picture,
    arc: null,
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
    this.tallGap = 16,
    this.roundMin,
    this.bleed = false,
    this.scrim,
    this.lyricsSideUp = false,
    this.topCovered,
    this.arc,
    this.turntable,
    this.side,
  });

  /// Given, a phone held sideways: the picture and the column of controls
  /// stand side by side in a page as high as the viewport, without the deck
  /// or anything below. [bleed], [arc] and [turntable] do not apply.
  final NowPlayingSideParts? side;

  /// Given (with [bleed], an upright window), the turntable stands over the
  /// full bleed where it fits (see [nowPlayingTurntable]).
  final NowPlayingTurntableParts? turntable;

  /// Given, the round cover kind is tried first (with [bleed], an upright
  /// window); where it does not fit the page is the full bleed.
  final NowPlayingArcParts? arc;

  /// The cover is a picture from the top edge of the screen (see
  /// [NowPlayingBleed]); the page is then given the status bar's strip too and
  /// takes its height from `viewPadding`.
  final bool bleed;

  /// The colour shading the status bar over the picture; null draws none.
  final Color? scrim;

  /// The cover shows its lyrics side, which is dark whatever the cover: where
  /// that side is drawn the shade is black.
  final bool lyricsSideUp;

  /// Set while the page is scrolled so far that its ground, not the picture,
  /// is behind the status bar.
  final ValueNotifier<bool>? topCovered;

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
  final double? roundMin;

  /// See [nowPlayingLayout].
  final double tallGap;

  /// The turntable's stage; it draws its own status bar shade, so that the
  /// shade goes with it in a flight.
  Widget _turntable(
    BuildContext context,
    NowPlayingLayout layout,
    NowPlayingTurntable over,
    double topInset,
  ) => SizedBox(
    height: over.stage,
    width: double.infinity,
    child: NowPlayingBleed(
      height: over.stage,
      topInset: topInset,
      child: Builder(
        builder: (context) =>
            turntable!.stage(context, over.geometry, layout.lyrics),
      ),
    ),
  );

  /// The picture with its fade and the status bar shade, in the room the
  /// square cover and the gaps around it take.
  Widget _bleed(
    BuildContext context,
    NowPlayingLayout layout,
    double topInset,
  ) => SizedBox(
    height: bleedHeight(layout, topInset),
    width: double.infinity,
    child: Align(
      alignment: Alignment.topCenter,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          SizedBox(
            width: double.infinity,
            height: layout.picture,
            child: NowPlayingBleed(
              height: layout.picture,
              topInset: topInset,
              // Below the provider, so the cover finds it.
              child: Builder(
                builder: (context) =>
                    cover(context, layout.side, layout.lyrics),
              ),
            ),
          ),
          Positioned(
            top: layout.picture * (1 - NowPlayingBleed.fade),
            left: 0,
            right: 0,
            height: layout.picture * NowPlayingBleed.fade + 0.5,
            child: const KGroundFade(),
          ),
          if (scrim case final color? when topInset > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: topInset * 2,
              child: KStatusScrim(
                color:
                    lyricsSideUp && layout.lyrics == NowPlayingLyricsKind.cover
                    ? Colors.black
                    : color,
              ),
            ),
        ],
      ),
    ),
  );

  /// The room of the picture: the square cover's with its gaps, or what a
  /// grown picture takes.
  static double bleedHeight(NowPlayingLayout layout, double topInset) =>
      math.max(
        topInset + layout.gap + layout.side + coverGap,
        layout.picture + lineGap,
      );

  /// How far outside the viewport the page stays in the semantics tree, so a
  /// screen reader reaches its end. The default (250) loses it in landscape
  /// with large text, where a block can start about 330 below the fold of a
  /// screen 360 high. A page that grows past this value needs a larger one: a
  /// block beyond it is lost to screen readers without an error. It only widens the
  /// semantics clip: the page is one box, laid out and painted the same
  /// whatever this is.
  static const _semanticsReach = ScrollCacheExtent.pixels(2000);

  Widget _scrollView(BuildContext context, Widget child) {
    final hasScope = KPullScope.maybeOf(context) != null;
    final Widget view = CustomScrollView(
      controller: controller,
      // With a pull scope the list always accepts drags so fitting pages can
      // hand downward pulls over. Without one, keep the platform physics as
      // they are so a fitting page does not take drags.
      physics: hasScope
          ? const AlwaysScrollableScrollPhysics(parent: ScrollPhysics())
          : const ScrollPhysics(),
      scrollCacheExtent: _semanticsReach,
      slivers: [SliverToBoxAdapter(child: child)],
    );
    if (!hasScope) return view;
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(
        dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
      ),
      child: view,
    );
  }

  /// The sideways page: the picture first, the controls over it.
  Widget _side(BuildContext context, NowPlayingSideParts parts) {
    final (:cover, :column, :bleed) = parts.layout;
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final drawn =
        lyrics == NowPlayingLyricsKind.cover &&
            !bleed &&
            cover.width >= NowPlayingCoverBox.coverLyricsMinSide
        ? NowPlayingLyricsKind.cover
        : NowPlayingLyricsKind.card;
    Widget picture(BuildContext context) =>
        this.cover(context, cover.width, drawn);
    return Stack(
      children: [
        // The square box keeps a margin on both sides of its cover.
        Positioned.fromRect(
          rect: bleed
              ? cover
              : Rect.fromCenter(
                  center: cover.center,
                  width: cover.width + NowPlayingCoverBox.sideMargin,
                  height: cover.height,
                ),
          child: bleed
              ? NowPlayingBleed(
                  height: cover.height,
                  topInset: 0,
                  child: Builder(builder: picture),
                )
              : Builder(builder: picture),
        ),
        if (bleed) ...[
          Positioned(
            top: 0,
            bottom: 0,
            left: cover.width * (1 - NowPlayingBleed.sideFade),
            width: cover.width * NowPlayingBleed.sideFade + 0.5,
            child: const KGroundFade(axis: Axis.horizontal),
          ),
          if (topInset > 0)
            Positioned(
              top: 0,
              left: 0,
              width: cover.width,
              height: topInset * 2,
              child: KStatusScrim(color: parts.scrim),
            ),
        ],
        Positioned.fromRect(rect: column, child: parts.column),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (side case final parts?) {
        // The same shape above the scroll view as upright, so turning the
        // phone keeps it.
        return Column(
          children: [
            Expanded(
              child: _scrollView(
                context,
                SizedBox(height: box.maxHeight, child: _side(context, parts)),
              ),
            ),
          ],
        );
      }
      final topInset = bleed ? MediaQuery.viewPaddingOf(context).top : 0.0;
      NowPlayingLayout layoutFor(NowPlayingLyricsKind chosen) =>
          nowPlayingLayout(
            width: box.maxWidth,
            height: box.maxHeight - topInset,
            bleed: bleed,
            topInset: topInset,
            bottomInset: MediaQuery.viewPaddingOf(context).bottom,
            screenHeight: MediaQuery.sizeOf(context).height,
            below: reservedBelow,
            line: lineHeight,
            titleLine: titleLineHeight,
            deck: deckHeight,
            // Kept while the lyrics are hidden: the cover must not move.
            cardRow: cardRow,
            blockRow: blockRow,
            tallGap: tallGap,
            roundMin: roundMin,
            chosen: chosen,
            arc: arc?.needs,
          );
      final over = turntable == null || !bleed
          ? null
          : nowPlayingTurntable(
              layoutFor: layoutFor,
              chosen: lyrics,
              width: box.maxWidth,
              topInset: topInset,
              seekBand: turntable!.seekBand,
              pixelRatio: MediaQuery.devicePixelRatioOf(context),
            );
      final layout = over?.layout ?? layoutFor(lyrics);
      final deckStage = over?.turntable;
      final round = layout.arc;
      final blockInRound =
          layout.lyrics == NowPlayingLyricsKind.under ||
          layout.lyrics == NowPlayingLyricsKind.title;
      final drawnDeck = deck(context, layout.lyrics, layout.row);
      Widget scrollView = _scrollView(
        context,
        Column(
          children: [
            if (round != null) ...[
              NowPlayingArcStack(
                place: round,
                topInset: topInset,
                parts: arc!,
                scrim:
                    lyricsSideUp && layout.lyrics == NowPlayingLyricsKind.cover
                    ? Colors.black
                    : scrim,
                cover: (context) => cover(context, layout.side, layout.lyrics),
                block: blockInRound
                    ? _block(context, arc!.block, titleLineHeight)
                    : null,
              ),
              KeyedSubtree(key: const ValueKey('below'), child: arc!.controls),
            ] else if (deckStage != null) ...[
              _turntable(context, layout, deckStage, topInset),
              const SizedBox(height: lineGap),
            ] else if (bleed)
              _bleed(context, layout, topInset)
            else ...[
              SizedBox(height: layout.gap),
              cover(context, layout.side, layout.lyrics),
              const SizedBox(height: coverGap),
            ],
            if (round == null && layout.lyrics == NowPlayingLyricsKind.under)
              _block(context, line, lineHeight),
            // The keys keep their state when a block goes or comes back.
            if (round == null) ...[
              KeyedSubtree(key: const ValueKey('title'), child: title),
              if (layout.lyrics == NowPlayingLyricsKind.title)
                _block(context, titleLine, titleLineHeight, gapAbove: true),
              KeyedSubtree(
                key: const ValueKey('below'),
                child: deckStage == null ? below : turntable!.below,
              ),
            ],
            if (!layout.deckPinned) drawnDeck,
          ],
        ),
      );
      if (bleed && topInset > 0) {
        scrollView = _TopGround(
          height: topInset,
          // Where the first text reaches the bar.
          from:
              (round?.textTop ??
                  (deckStage == null
                      ? bleedHeight(layout, topInset)
                      : deckStage.stage + lineGap)) -
              topInset -
              KSpace.x8,
          covered: topCovered,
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

/// The page ground coming in behind the status bar as the page scrolls past
/// [from], so no text runs under the clock.
class _TopGround extends StatefulWidget {
  const _TopGround({
    required this.height,
    required this.from,
    required this.covered,
    required this.child,
  });

  final double height;
  final double from;
  final ValueNotifier<bool>? covered;
  final Widget child;

  @override
  State<_TopGround> createState() => _TopGroundState();
}

class _TopGroundState extends State<_TopGround> {
  double _offset = 0;

  @override
  void initState() {
    super.initState();
    // A new page starts unscrolled, whatever the one before it left.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.covered?.value = false;
    });
  }

  /// How far the ground has come in.
  static const double _over = KSpace.x6;

  bool _on(ScrollMetrics metrics, int depth) {
    if (depth != 0 || metrics.axis != Axis.vertical) return false;
    final offset = metrics.pixels;
    if (offset == _offset) return false;
    // A change of metrics is reported during layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _offset = offset);
      widget.covered?.value = _opacity > 0.5;
    });
    return false;
  }

  double get _opacity => ((_offset - widget.from) / _over).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _on(n.metrics, n.depth),
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) => _on(n.metrics, n.depth),
          child: widget.child,
        ),
      ),
      if (_opacity > 0)
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: widget.height,
          child: Opacity(
            opacity: _opacity,
            child: const KGroundFade(solid: true),
          ),
        ),
    ],
  );
}
