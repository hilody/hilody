import '../../../text/domain/reading_segment.dart';
import '../lyrics.dart';

/// The words of the reading line, timed from [words] of the text it reads:
/// each aligned segment takes the times of its two ends in that text, spread
/// evenly inside a word. Both [words] and the segments index the shown text.
List<LyricWord> readingSweep(
  List<LyricWord> words,
  List<ReadingSegment> segments,
) {
  if (words.isEmpty) return const [];

  Duration within(LyricWord word, int at) => at <= word.from
      ? word.start
      : at >= word.to
      ? word.end
      : word.start +
            (word.end - word.start) *
                ((at - word.from) / (word.to - word.from));

  // Between two words a segment starts with the next and ends with the last.
  Duration startAt(int at) {
    final word = words.where((w) => w.to > at).firstOrNull;
    return word == null ? words.last.end : within(word, at);
  }

  Duration endAt(int at) {
    final word = words.where((w) => w.from < at).lastOrNull;
    return word == null ? words.first.start : within(word, at);
  }

  return [
    for (final segment in segments)
      () {
        final start = startAt(segment.srcStart);
        final end = endAt(segment.srcEnd);
        return LyricWord(
          start,
          end < start ? start : end,
          segment.readStart,
          segment.readEnd,
        );
      }(),
  ];
}
