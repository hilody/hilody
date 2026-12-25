import 'lyrics.dart';

/// A line with more words than this is not timed word by word.
const maxLyricWords = 200;

/// How long the last word lasts, at most, when nothing says where it ends.
const _openWordMax = Duration(seconds: 1);

/// The words of one line from its [pieces]: each a time mark and the text that
/// follows it, offset already applied. [text] is what the line shows: the
/// joined pieces, trimmed or not; [LyricWord.from] and [LyricWord.to] index
/// into it. [nextTime] is the first line time later than [lineTime].
///
/// A blank piece is no word, its mark only ends the word before it. Without
/// such a mark the last word ends at [nextTime], at most one second after it
/// starts. Empty when the marks cannot be trusted, so the line is followed as
/// a whole: a mark earlier than the one before it, the first word at or after
/// [nextTime], every mark before [lineTime], a single word with no closing
/// mark, or more than [maxLyricWords] words.
List<LyricWord> lyricWordsOf(
  List<(Duration, String)> pieces, {
  required String text,
  required Duration lineTime,
  Duration? nextTime,
}) {
  final lead = [for (final (_, piece) in pieces) piece].join().indexOf(text);
  if (lead < 0) return const [];
  final words = <LyricWord>[];
  Duration? last;
  var closed = false;
  var at = 0;
  for (var i = 0; i < pieces.length; i++) {
    final (time, piece) = pieces[i];
    final word = piece.trim();
    // A blank first piece only carries the line time: it is not a mark.
    if (i > 0 || word.isNotEmpty) {
      if (last != null && time < last) return const [];
      last = time;
      if (word.isEmpty) {
        closed = true;
      } else {
        if (words.length == maxLyricWords) return const [];
        final from = at + piece.length - piece.trimLeft().length - lead;
        var end = i + 1 < pieces.length ? pieces[i + 1].$1 : null;
        if (end == null) {
          end = time + _openWordMax;
          if (nextTime != null && nextTime > time && nextTime < end) {
            end = nextTime;
          }
        }
        closed = false;
        words.add(LyricWord(time, end, from, from + word.length));
      }
    }
    at += piece.length;
  }
  if (words.isEmpty ||
      (words.length == 1 && !closed) ||
      (nextTime != null && words.first.start >= nextTime) ||
      last! < lineTime) {
    return const [];
  }
  return words;
}
