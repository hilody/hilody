import 'dart:math' as math;

import '../../tokens/k_space.dart';
import 'arc_geometry.dart';
import 'k_bottom_deck.dart';
import 'now_playing_cover_box.dart';
import 'now_playing_scroll_page.dart';

/// A window lower than this has no room to pin the deck.
const double nowPlayingPinnedMinHeight = 480;

/// Free room between the arc's lowest point over the text and the text.
const double nowPlayingArcTextGap = KSpace.x4;

/// How far the text moves down for the bar that comes out.
const double nowPlayingArcBarOut = 34;

/// Gap over the controls under the text and under the column.
const double _overControls = KSpace.x3;

/// Edge of the column on the right: its distance from the screen's side, its
/// width (four icon buttons of 48) and the gap to the text.
const double nowPlayingArcColumnRight = KSpace.x4;
const double nowPlayingArcColumnWidth = 48;
const double _columnGap = KSpace.x3;
const double _columnHeight = 4 * nowPlayingArcColumnWidth;

/// Width of the text beside the column, on a page [width] wide.
double nowPlayingArcTextWidth(double width) =>
    width -
    nowPlayingArcColumnRight -
    nowPlayingArcColumnWidth -
    _columnGap -
    KSpace.x6;

/// What the round cover needs below it at the current text size: [text] is the
/// title, artist and format line; [controls] the transport and sound bar.
typedef NowPlayingArcNeeds = ({double text, double controls});

/// Where the pieces of the round cover stand, from the top of the screen.
typedef NowPlayingArcPlace = ({
  ArcGeometry geometry,
  double textTop,
  double columnTop,
  double controlsTop,
});

/// The layout of the round cover in a window [width] × [height] (status bar
/// included), or null where its text or its column does not fit.
///
/// Spare height goes first to the deck's row ([blockRow] beside the lyrics
/// block or the lyrics on the cover, else [cardRow]), then to the cover, at
/// most 30 % of the width. The lyrics [block] is drawn over the title for the
/// kinds under the cover and under the title, where it fits; else the lyrics
/// are a page of the deck. The sizes depend on the text size alone, never on
/// the song.
NowPlayingLayout? nowPlayingArcLayout({
  required double width,
  required double height,
  required double topInset,
  required double bottomInset,
  required double screenHeight,
  required double block,
  required double deck,
  required NowPlayingArcNeeds needs,
  TallRow? cardRow,
  TallRow? blockRow,
  double? roundMin,
  required NowPlayingLyricsKind chosen,
}) {
  // A sum of scaled heights may land a hair under a whole dp.
  const hair = 1e-6;
  final pinned = screenHeight >= nowPlayingPinnedMinHeight;
  final compact = deck - KBottomDeck.headHeight;
  final base = ArcGeometry(width: width);
  final low = base.lowestOver(
    KSpace.x6,
    KSpace.x6 + nowPlayingArcTextWidth(width),
  );
  final columnTop = math.max(
    base.edgeAt(width - nowPlayingArcColumnRight - nowPlayingArcColumnWidth) +
        48,
    topInset + KSpace.x2,
  );
  // The lowest the text and the column may reach.
  final limit =
      (height -
              bottomInset -
              KBottomDeck.headHeight -
              compact -
              needs.controls -
              _overControls +
              hair)
          .floorToDouble();

  NowPlayingLayout? fit(
    NowPlayingLyricsKind kind,
    double blockHeight,
    TallRow? tall,
  ) {
    final textHeight =
        (blockHeight > 0 ? blockHeight + KSpace.x4 : KSpace.x4) + needs.text;
    var room = math.min(
      limit - nowPlayingArcBarOut - (low + nowPlayingArcTextGap + textHeight),
      limit - (columnTop + _columnHeight),
    );
    if (room < 0) return null;
    var row = compact;
    if (tall != null && pinned && tall.min <= KBottomDeck.maxRowHeight) {
      final most = compact + room;
      if (most >= tall.min) {
        row = math
            .min(math.min(tall.want, most), KBottomDeck.maxRowHeight)
            .floorToDouble();
        room -= row - compact;
      }
    }
    final spare = math.max(0.0, math.min(room, width * 0.3)).floorToDouble();
    final geometry = ArcGeometry(width: width, spare: spare);
    return (
      gap: 0,
      side: width,
      row: row,
      lyrics: kind,
      deckPinned: pinned,
      picture: geometry.coverHeight,
      arc: (
        geometry: geometry,
        textTop: low + spare + nowPlayingArcTextGap,
        columnTop: columnTop + spare,
        controlsTop:
            height -
            bottomInset -
            KBottomDeck.headHeight -
            row -
            needs.controls,
      ),
    );
  }

  switch (chosen) {
    case NowPlayingLyricsKind.under || NowPlayingLyricsKind.title:
      final withBlock = fit(chosen, block, blockRow);
      if (withBlock != null) return withBlock;
    case NowPlayingLyricsKind.cover:
      final side = fit(chosen, 0, blockRow);
      if (side != null &&
          nowPlayingArcCoverRoom(side.arc!.geometry) - topInset >=
              NowPlayingCoverBox.coverLyricsMinSide) {
        return side;
      }
    case NowPlayingLyricsKind.card:
  }
  // The page of lyrics is worth less here: the round cover leaves little.
  return fit(
    NowPlayingLyricsKind.card,
    0,
    cardRow == null || roundMin == null
        ? cardRow
        : (want: cardRow.want, min: roundMin),
  );
}

/// How far down the cover is clear of the resting bar's touch band.
double nowPlayingArcCoverRoom(ArcGeometry geometry) =>
    geometry.track(0).point(1).dy - arcBandHalf;
