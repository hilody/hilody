import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyric_stanzas.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';

/// Lines at [seconds]; an empty text is a gap.
List<LyricLine> _lines(List<(num, String)> rows) => [
  for (final (s, t) in rows)
    LyricLine(Duration(milliseconds: (s * 1000).round()), t),
];

List<LyricLine> _even(int n) =>
    _lines([for (var i = 0; i < n; i++) (i * 4, 'l$i')]);

void main() {
  test('a timed empty line ends a stanza', () {
    final lines = _lines([(0, ''), (1, 'a'), (2, 'b'), (3, ''), (4, 'c')]);
    expect(lyricStanzas(lines), [-1, 0, 0, -1, 1]);
  });

  test('short runs stay whole', () {
    expect(lyricStanzas(_even(1)), [0]);
    expect(lyricStanzas(_even(6)), [0, 0, 0, 0, 0, 0]);
  });

  test('a long run is cut at its longest wait', () {
    // The wait before line 5 is the longest.
    final lines = _lines([
      for (final (i, t) in [0, 3, 6, 9, 12, 20, 23, 26, 29].indexed) (t, 'l$i'),
    ]);
    expect(lyricStanzas(lines), [0, 0, 0, 0, 0, 1, 1, 1, 1]);
  });

  test('no piece has one line, even when its wait is the longest', () {
    final lines = _lines([
      for (final (i, t) in [0, 9, 10, 11, 12, 13, 22].indexed) (t, 'l$i'),
    ]);
    final stanzas = lyricStanzas(lines);
    for (var s = 0; s <= stanzas.last; s++) {
      expect(stanzas.where((v) => v == s).length, greaterThanOrEqualTo(2));
    }
    expect(stanzas.last, greaterThan(0));
  });

  test('even times cut after four lines; equal times are no wait', () {
    expect(lyricStanzas(_even(7)), [0, 0, 0, 0, 1, 1, 1]);
    final same = _lines([for (var i = 0; i < 8; i++) (0, 'l$i')]);
    expect(lyricStanzas(same), [0, 0, 0, 0, 1, 1, 1, 1]);
    expect(lyricLineEnds(same), everyElement(isNull));
  });

  test('ten thousand lines are quick', () {
    final lines = _even(10000);
    final watch = Stopwatch()..start();
    lyricStanzas(lines);
    lyricLineEnds(lines);
    lyricStanzaRepeats(lines, lyricStanzas(lines));
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('stanzas take turns and a gap is no stanza', () {
    final lines = _lines([(1, 'a'), (2, ''), (6, 'b'), (7, ''), (9, 'c')]);
    expect(chatSides(lyricStanzas(lines)), [false, false, true, false, false]);
  });

  test('a line ends at the next later time', () {
    final lines = _lines([(1, 'a'), (1, 'b'), (3, ''), (10, 'c'), (12, '')]);
    final ends = lyricLineEnds(lines);
    expect(ends.map((e) => e?.inSeconds), [3, 3, 10, 12, null]);
    expect(lyricGapShown(lines, ends, 2), isTrue);
    expect(lyricGapShown(lines, ends, 4), isFalse, reason: 'ends the song');
    final short = _lines([(1, ''), (3.9, 'a')]);
    expect(lyricGapShown(short, lyricLineEnds(short), 0), isFalse);
  });

  test('only a whole stanza sung again counts', () {
    final lines = _lines([
      (1, 'oh'),
      (2, 'yes'),
      (3, ''),
      (4, 'oh'),
      (5, ''),
      (6, 'oh'),
      (7, 'yes'),
    ]);
    expect(lyricStanzaRepeats(lines, lyricStanzas(lines)), {5: 2});
  });

  test('the line shown stays the one just sung over an unshown gap', () {
    LyricLine at(int seconds, [String text = '']) =>
        LyricLine(Duration(seconds: seconds), text);
    final lines = [
      at(0), // a short lead-in
      at(2, 'a'),
      at(10), // 2 s of music
      at(12, 'b'),
      at(20), // 5 s of music
      at(25, 'c'),
      at(30), // ends the song
    ];
    final ends = lyricLineEnds(lines);
    expect(
      [for (var i = -1; i < lines.length; i++) lyricShownLine(lines, ends, i)],
      [-1, -1, 1, 1, 3, 4, 5, 5],
    );
  });
}
