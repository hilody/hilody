import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

/// What the page's blocks take at 100, 130 and 200 % text: from the title to
/// the sound bar (with the seek block), and the deck's row.
const _blocks = <int, (double, TallRow)>{
  100: (288, (want: 144, min: 96)),
  130: (306.16, (want: 176, min: 120)),
  200: (350.4, (want: 176, min: 175)),
};

/// Seek slot and the gap over it: the turntable draws neither.
const double _seekBand = 80;

/// Per window: text percent, bottom bar, stage height and unit (null: the
/// full bleed is drawn). Status bar 24. Worked out from the full bleed's sums
/// and the mockup's `armGeo`.
const _table = [
  (
    Size(360, 800),
    [
      (100, 24, 389, 271.82),
      (100, 48, 384, 270.00),
      (130, 24, 384, 270.00),
      (130, 48, 424, 303.10),
      (200, 24, 424, 303.10),
      (200, 48, 400, 281.65),
    ],
  ),
  (
    Size(360, 640),
    [
      (100, 24, 327, null),
      (100, 48, 303, null),
      (130, 24, 308, null),
      (130, 48, 284, null),
      (200, 24, 268, null),
      (200, 48, 268, null),
    ],
  ),
  (
    Size(393, 873),
    [
      (100, 24, 457, 332.83),
      (100, 48, 438, 315.87),
      (130, 24, 417, 297.13),
      (130, 48, 417, 297.13),
      (200, 24, 457, 332.83),
      (200, 48, 457, 332.83),
    ],
  ),
  (
    Size(412, 915),
    [
      (100, 24, 476, 349.95),
      (100, 48, 476, 349.95),
      (130, 24, 453, 329.43),
      (130, 48, 436, 314.26),
      (200, 24, 476, 349.95),
      (200, 48, 476, 349.95),
    ],
  ),
  (
    Size(600, 960),
    [
      (100, 24, 647, 504.31),
      (100, 48, 623, 482.97),
      (130, 24, 628, 487.41),
      (130, 48, 604, 466.07),
      (200, 24, 584, 450.00),
      (200, 48, 560, 450.00),
    ],
  ),
  (
    Size(800, 1280),
    [
      (100, 24, 880, 714.02),
      (100, 48, 880, 714.02),
      (130, 24, 880, 714.02),
      (130, 48, 880, 714.02),
      (200, 24, 880, 714.02),
      (200, 48, 880, 714.02),
    ],
  ),
];

NowPlayingLayout _bleed(
  Size size,
  int text,
  double inset, {
  bool bleed = true,
  NowPlayingLyricsKind chosen = NowPlayingLyricsKind.card,
}) {
  final (below, card) = _blocks[text]!;
  return nowPlayingLayout(
    width: size.width,
    height: size.height - 24,
    bottomInset: inset,
    screenHeight: size.height,
    below: below,
    line: 88,
    titleLine: 56,
    deck: 73,
    cardRow: card,
    chosen: chosen,
    bleed: bleed,
    topInset: bleed ? 24 : 0,
  );
}

({NowPlayingLayout layout, NowPlayingTurntable? turntable}) _page(
  Size size,
  int text,
  double inset, {
  bool bleed = true,
  NowPlayingLyricsKind chosen = NowPlayingLyricsKind.card,
  double pixelRatio = 1,
}) => nowPlayingTurntable(
  layoutFor: (at) => _bleed(size, text, inset, bleed: bleed, chosen: at),
  chosen: chosen,
  width: size.width,
  topInset: 24,
  seekBand: _seekBand,
  pixelRatio: pixelRatio,
);

void main() {
  for (final (size, cells) in _table) {
    test('the turntable at ${size.width} x ${size.height}', () {
      for (final (text, inset, stage, unit) in cells) {
        final (:layout, turntable: got) = _page(size, text, inset.toDouble());
        final reason = '$text % text, bottom bar $inset';
        if (unit == null) {
          expect(got, isNull, reason: reason);
          continue;
        }
        expect(got, isNotNull, reason: reason);
        expect(got!.stage, stage.floorToDouble(), reason: reason);
        expect(got.geometry.unit, closeTo(unit, 0.01), reason: reason);
        // The stage is the full bleed's picture room and the seek band, down
        // to a whole pixel of the screen.
        final room =
            NowPlayingScrollPage.bleedHeight(layout, 24) - 8 + _seekBand;
        expect(got.stage, room.floorToDouble());
        expect(
          _page(
            size,
            text,
            inset.toDouble(),
            pixelRatio: 2.75,
          ).turntable!.stage,
          (room * 2.75).floorToDouble() / 2.75,
        );
        expect(got.geometry.lowest, lessThanOrEqualTo(got.stage - 64));
      }
    });
  }

  // Window, bottom bar, the chosen place, what is drawn: with the turntable
  // or the full bleed, and where the lyrics are.
  const under = NowPlayingLyricsKind.under;
  const title = NowPlayingLyricsKind.title;
  const card = NowPlayingLyricsKind.card;
  for (final (size, inset, chosen, turns, drawn) in [
    (const Size(360, 760), 24.0, under, true, card),
    (const Size(360, 780), 48.0, under, true, card),
    (const Size(393, 786), 24.0, under, true, card),
    (const Size(412, 800), 24.0, under, true, card),
    (const Size(360, 760), 24.0, title, true, title),
    (const Size(360, 780), 48.0, title, true, title),
    (const Size(393, 786), 24.0, title, true, title),
    (const Size(412, 800), 24.0, title, true, title),
    // Both sides of each limit of the range that takes the card.
    (const Size(360, 728), 24.0, under, true, card),
    (const Size(360, 729), 24.0, under, true, card),
    (const Size(360, 766), 24.0, under, true, card),
    (const Size(360, 767), 24.0, under, true, under),
    (const Size(360, 704), 24.0, title, true, card),
    (const Size(360, 705), 24.0, title, true, card),
    (const Size(360, 734), 24.0, title, true, card),
    (const Size(360, 735), 24.0, title, true, title),
    (const Size(393, 759), 24.0, title, true, card),
    (const Size(393, 760), 24.0, title, true, title),
    (const Size(412, 805), 24.0, under, true, card),
    (const Size(412, 806), 24.0, under, true, under),
    // Not even with the card: the full bleed keeps the lyrics where chosen.
    (const Size(412, 709), 24.0, title, false, title),
    (const Size(412, 710), 24.0, title, true, card),
  ]) {
    test(
      'lyrics ${chosen.name} at ${size.width} x ${size.height}, bar $inset',
      () {
        final page = _page(size, 100, inset, chosen: chosen);
        expect(page.turntable != null, turns);
        expect(page.layout.lyrics, drawn);
        expect(page.layout, _bleed(size, 100, inset, chosen: drawn));
      },
    );
  }

  test('a window that is not upright draws no turntable', () {
    // Room enough, but the page drew no full-bleed picture.
    const size = Size(393, 873);
    expect(_page(size, 100, 24, bleed: false).turntable, isNull);
  });
}
