import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/ui/lyric_sweep.dart';

Duration _s(int s) => Duration(seconds: s);

void main() {
  test('spans follow the text without its bracketed readings', () {
    const text = '夜空(よぞら)を見る';
    final words = [
      LyricWord(_s(1), _s(2), 0, 7),
      LyricWord(_s(2), _s(3), 7, 10),
    ];
    final shown = [
      for (final s in lyricSweepSpans(words, text, '夜空を見る')) (s.from, s.to),
    ];
    expect(shown, [(0, 2), (2, 5)]);
    expect(lyricSweepSpans(words, text, text).last.from, 7);
    expect(lyricSweepSpans(words, text, 'another text'), isEmpty);
  });
}
