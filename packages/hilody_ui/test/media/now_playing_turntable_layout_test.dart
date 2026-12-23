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
    chosen: NowPlayingLyricsKind.card,
    bleed: bleed,
    topInset: bleed ? 24 : 0,
  );
}

NowPlayingTurntable? _turntable(Size size, NowPlayingLayout layout) =>
    nowPlayingTurntable(
      layout,
      width: size.width,
      topInset: 24,
      seekBand: _seekBand,
    );

void main() {
  for (final (size, cells) in _table) {
    test('the turntable at ${size.width} x ${size.height}', () {
      for (final (text, inset, stage, unit) in cells) {
        final layout = _bleed(size, text, inset.toDouble());
        final got = _turntable(size, layout);
        final reason = '$text % text, bottom bar $inset';
        if (unit == null) {
          expect(got, isNull, reason: reason);
          continue;
        }
        expect(got, isNotNull, reason: reason);
        expect(got!.stage, closeTo(stage, 1e-9), reason: reason);
        expect(got.geometry.unit, closeTo(unit, 0.01), reason: reason);
        // The stage is the full bleed's picture room and the seek band.
        expect(
          got.stage,
          NowPlayingScrollPage.bleedHeight(layout, 24) - 8 + _seekBand,
        );
        expect(got.geometry.lowest, lessThanOrEqualTo(got.stage - 64));
      }
    });
  }

  test('a window that is not upright draws no turntable', () {
    // Room enough, but the page drew no full-bleed picture.
    const size = Size(393, 873);
    expect(_turntable(size, _bleed(size, 100, 24, bleed: false)), isNull);
  });
}
