import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const _bar = 24.0;

/// Title, artist and format line at [scale]; the lyrics block under the title.
NowPlayingArcNeeds _needs(double scale) => (
  text: 48 * (scale > 1.4 ? scale : 1) + (scale > 1 ? 13 * scale : 8) + 16,
  controls: 136,
);

NowPlayingLayout _layout(
  Size window, {
  double bottom = 24,
  double scale = 1,
  NowPlayingLyricsKind chosen = NowPlayingLyricsKind.under,
  bool bleed = true,
  double? roundMin,
}) => nowPlayingLayout(
  width: window.width,
  height: window.height - _bar,
  topInset: _bar,
  bottomInset: bottom,
  screenHeight: window.height,
  below: 200,
  line: 96 * scale,
  titleLine: 56 * scale,
  // The page's deck: the same at every text size.
  deck: 73,
  cardRow: (want: 144, min: 96),
  blockRow: (want: 82, min: 78),
  roundMin: roundMin,
  chosen: chosen,
  bleed: bleed,
  arc: _needs(scale),
);

void main() {
  test('the text and the column stand where the arc leaves room', () {
    final at = _layout(const Size(393, 873));
    final place = at.arc!;
    expect(at.lyrics, NowPlayingLyricsKind.under);
    // The column allows 57, the text 51: 36 of them to the row of 46.
    expect(at.row, 82);
    expect(place.geometry.spare, 15);
    expect(place.textTop, closeTo(382.9 + 15 + 16, 0.1));
    expect(place.columnTop, closeTo(330.8 + 48 + 15, 0.1));
    // Bottom inset, deck with its row and the controls under it.
    expect(place.controlsTop, 873 - 24 - 27 - 82 - 136);
    expect(at.side, 393);
    expect(at.picture, place.geometry.coverHeight);
    expect(at.gap, 0);
  });

  test('a tall window gives the row first, then the cover', () {
    final at = _layout(const Size(412, 915));
    expect(at.row, 82);
    expect(at.arc!.geometry.spare, 38);
    final tall = _layout(const Size(412, 1100));
    expect(tall.row, 82);
    // At most 30 % of the width; the rest stays over the controls.
    expect(tall.arc!.geometry.spare, (412 * 0.3).floor());
  });

  test('less than the least for a tall row keeps it compact', () {
    final at = _layout(const Size(360, 800));
    expect(at.arc, isNotNull);
    expect(at.row, 46);
    expect(at.arc!.geometry.spare, 9);
  });

  test('lyrics on the card take its page instead of the block', () {
    final at = _layout(const Size(393, 873), chosen: NowPlayingLyricsKind.card);
    expect(at.lyrics, NowPlayingLyricsKind.card);
    // 57 spare: all of it to the card's row, up to 144.
    expect(at.row, 103);
    expect(at.arc!.geometry.spare, 0);
  });

  test('the page of lyrics is worth less under the round cover', () {
    NowPlayingLayout at(double? least) => _layout(
      const Size(393, 852),
      chosen: NowPlayingLyricsKind.card,
      roundMin: least,
    );
    expect(at(null).row, 46);
    final round = at(82);
    expect(round.row, inInclusiveRange(82, 95));
    expect(KBottomDeck.roundLyricsRow(TextScaler.noScaling), 82);
    expect(KBottomDeck.roundLyricsRow(const TextScaler.linear(2)), isNull);
  });

  test('the block under the title is the block under the cover', () {
    final under = _layout(const Size(393, 873));
    final title = _layout(
      const Size(393, 873),
      chosen: NowPlayingLyricsKind.title,
    );
    expect(title.lyrics, NowPlayingLyricsKind.title);
    expect(title.arc, under.arc);
  });

  test('lyrics on the cover need room over the arc', () {
    final at = _layout(
      const Size(393, 873),
      chosen: NowPlayingLyricsKind.cover,
    );
    expect(at.lyrics, NowPlayingLyricsKind.cover);
    expect(
      nowPlayingArcCoverRoom(at.arc!.geometry),
      greaterThanOrEqualTo(NowPlayingCoverBox.coverLyricsMinSide + _bar),
    );
  });

  for (final window in const [Size(393, 873), Size(360, 800)]) {
    for (final scale in const [1.0, 1.3]) {
      test('is drawn at $window, text $scale', () {
        expect(_layout(window, scale: scale).arc, isNotNull);
      });
    }
  }

  test('a block that does not fit moves the lyrics to the card', () {
    expect(
      _layout(const Size(360, 800), scale: 1.3).lyrics,
      NowPlayingLyricsKind.card,
    );
  });

  for (final (name, window, scale) in const [
    ('a short window', Size(360, 640), 1.0),
    ('large text', Size(360, 700), 2.0),
  ]) {
    test('gives way to the full bleed in $name', () {
      final at = _layout(window, scale: scale);
      expect(at.arc, isNull);
      expect(at.picture, greaterThan(0));
    });
  }

  test('200 % text at 360 × 800 keeps the arc, its lyrics on the card', () {
    final at = _layout(const Size(360, 800), scale: 2);
    expect(at.arc, isNotNull);
    expect(at.lyrics, NowPlayingLyricsKind.card);
  });

  test('is not drawn in a window that is not upright', () {
    expect(_layout(const Size(873, 393), bleed: false).arc, isNull);
  });
}
