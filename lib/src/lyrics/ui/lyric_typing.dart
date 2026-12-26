import 'package:characters/characters.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../domain/lyrics.dart';

/// Scripts whose letters join: split apart, the shaping may break. Hebrew,
/// Arabic and the Indic scripts, Mongolian, the Arabic presentation forms.
final _joined = RegExp(
  '[\u0590-\u0DFF\u1800-\u18AF\uFB50-\uFDFF\uFE70-\uFEFF]',
);

/// [words], timed on [text], as the spans of a [KTextSweep] that types them:
/// one character as displayed at a time, each lit at once at its own time.
/// [text] is the text on screen and [words] are on it (see `lyricShownWords`).
///
/// A word's characters share its time evenly, the space after it goes with the
/// last one; a word of a joining script, and a [ruby] cell, light whole. Text
/// before the first word shows from the start, text after the last one when
/// that word ends. Without words everything shows from the start: no time is
/// guessed.
List<KSweepSpan> lyricTypedSpans(
  String text,
  List<LyricWord> words, {
  List<KRubySpan> ruby = const [],
}) {
  final units = <({int from, int to, Duration at})>[];
  void add(int from, int to, Duration at) {
    if (from < to) units.add((from: from, to: to, at: at));
  }

  if (words.isEmpty) {
    add(0, text.length, Duration.zero);
  } else {
    add(0, words.first.from, Duration.zero);
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      final next = i + 1 < words.length ? words[i + 1].from : word.to;
      final own = text.substring(word.from, word.to);
      if (_joined.hasMatch(own)) {
        add(word.from, next, word.start);
        continue;
      }
      final letters = own.characters;
      final count = letters.length;
      var from = word.from;
      var k = 0;
      for (final letter in letters) {
        final to = from + letter.length;
        add(
          from,
          k == count - 1 ? next : to,
          word.start + (word.end - word.start) * (k / count),
        );
        from = to;
        k++;
      }
    }
    add(words.last.to, text.length, words.last.end);
  }

  // A reading cut in two would show half its annotation.
  for (final cell in ruby) {
    final first = units.indexWhere((u) => u.to > cell.start);
    if (first < 0) continue;
    var end = first;
    var at = units[first].at;
    while (end < units.length && units[end].from < cell.end) {
      if (units[end].at < at) at = units[end].at;
      end++;
    }
    if (end - first < 2) continue;
    units.replaceRange(first, end, [
      (from: units[first].from, to: units[end - 1].to, at: at),
    ]);
  }

  return [
    for (final unit in units)
      KSweepSpan(start: unit.at, end: unit.at, from: unit.from, to: unit.to),
  ];
}
