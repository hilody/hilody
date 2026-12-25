import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_sweep.dart';
import 'package:hilody/src/text/domain/reading_segment.dart';

Duration _ms(int ms) => Duration(milliseconds: ms);

ReadingSegment _seg(int from, int to) =>
    ReadingSegment(srcStart: from, srcEnd: to, readStart: from, readEnd: to);

List<(int, int)> _times(List<LyricWord> words) => [
  for (final w in words) (w.start.inMilliseconds, w.end.inMilliseconds),
];

void main() {
  // Two words of four characters with a blank between them.
  final words = [
    LyricWord(_ms(0), _ms(400), 0, 4),
    LyricWord(_ms(1000), _ms(1800), 5, 9),
  ];

  test('a segment inside a word takes its share of the time', () {
    expect(_times(readingSweep(words, [_seg(0, 1), _seg(1, 3)])), [
      (0, 100),
      (100, 300),
    ]);
  });

  test('a segment over several words runs from the first to the last', () {
    expect(_times(readingSweep(words, [_seg(2, 7)])), [(200, 1400)]);
  });

  test('a segment at the blank keeps to the word beside it', () {
    expect(_times(readingSweep(words, [_seg(4, 7), _seg(2, 5)])), [
      (1000, 1400),
      (200, 400),
    ]);
  });

  test('nothing to read, nothing to sweep', () {
    expect(readingSweep(words, const []), isEmpty);
    expect(readingSweep(const [], [_seg(0, 1)]), isEmpty);
  });
}
