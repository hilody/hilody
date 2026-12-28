import 'package:flutter/foundation.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:material_ui/material_ui.dart';

import '../../text/domain/inline_readings.dart';
import '../domain/lyric_stanzas.dart' show lyricLineEnds;
import '../domain/lyrics.dart';
import 'lyric_clock.dart';

/// Opacity of what is not sung yet, against what is.
const lyricUnsung = 0.65;

/// The same over the cover and in the accent colour.
const lyricUnsungOnCover = 0.8;

/// The direction of the first letter that has one; null leaves the page's.
TextDirection? lyricDirectionOf(String text) => Bidi.startsWithRtl(text)
    ? TextDirection.rtl
    : Bidi.startsWithLtr(text)
    ? TextDirection.ltr
    : null;

/// [words], timed on [text], moved onto the [shown] text: [text] itself, or
/// [text] without its bracketed readings. Empty for any other text.
List<LyricWord> lyricShownWords(
  List<LyricWord> words,
  String text,
  String shown,
) {
  if (words.isEmpty || shown == text) return words;
  final inline = inlineReadings(text);
  if (inline.shown != shown) return const [];
  final moved = inline.sourceToShown;
  return [
    for (final word in words)
      LyricWord(word.start, word.end, moved[word.from], moved[word.to]),
  ];
}

/// [words] as the spans of a [KTextSweep]. [atOnce] lights each whole at its
/// start, for where nothing may move.
List<KSweepSpan> lyricSweepSpans(
  List<LyricWord> words, {
  bool atOnce = false,
}) => [
  for (final word in words)
    KSweepSpan(
      start: word.start,
      end: atOnce ? word.start : word.end,
      from: word.from,
      to: word.to,
    ),
];

/// The stretch of the track [words] are sung over; null without words.
LyricRange? lyricSweepRange(List<LyricWord> words) {
  if (words.isEmpty) return null;
  var to = words.first.end;
  for (final word in words) {
    if (word.end > to) to = word.end;
  }
  return (from: words.first.start, to: to);
}

/// The stretch the rows of line [index] roll over: that of its word times
/// ([words]), else from its start to the next line, the end of the track
/// ([length]) for the last one, five seconds when that is unknown.
LyricRange lyricRollRange(
  List<LyricLine> lines,
  int index,
  List<LyricWord> words,
  Duration? length,
) {
  final sung = lyricSweepRange(words);
  if (sung != null) return sung;
  final from = lines[index].time;
  final to = lyricLineEnds(lines)[index] ?? length;
  return (
    from: from,
    to: to != null && to > from ? to : from + const Duration(seconds: 5),
  );
}

/// How a sung line is swept: its [words], and the [position] while it is the
/// current one.
typedef LyricSweep = ({
  List<LyricWord> words,
  ValueListenable<Duration>? position,
  double unsung,

  /// Colour of the sung part of the current line's ruby and small rows, which
  /// are dimmed otherwise.
  Color sung,

  /// Animations are off: each word lights at once.
  bool atOnce,

  /// How the word being sung is told apart, over no words yet.
  KSweepMark? mark,
});

/// The direction and alignment of a sung line's own text: a right to left one
/// is laid out as such and stays on the side [align] put it. Nulls change
/// nothing.
(TextDirection?, TextAlign?) lyricTextLayout(String text, TextAlign align) =>
    lyricDirectionOf(text) != TextDirection.rtl
    ? (null, null)
    : (TextDirection.rtl, align == TextAlign.start ? TextAlign.end : align);

/// [child], a text of [spans], swept up to [position]; as it is without spans.
/// The widget is there with or without a [position], so a line keeps its tree
/// when it becomes the sung one. [reached] is told the height of the row being
/// sung, within [child]; only while there is a [position].
Widget sweptText(
  Widget child, {
  required List<KSweepSpan> spans,
  required ValueListenable<Duration>? position,
  double unsung = lyricUnsung,
  List<KRubySpan> ruby = const [],
  ValueChanged<double>? reached,
  Color? behind,
  KSweepMark? mark,
}) => spans.isEmpty && behind == null
    ? child
    : KTextSweep(
        spans: spans,
        position: position,
        unsung: unsung,
        ruby: ruby,
        behind: behind,
        mark: mark,
        // A caret nothing draws, to hear which row the voice is on. Without a
        // position it would stand at the end and report the last row.
        caret: position == null || reached == null
            ? null
            : KSweepCaret(
                paint: (_, _, _) {},
                on: const AlwaysStoppedAnimation(false),
                moved: (_, cell) => reached(cell.center.dy),
              ),
        child: child,
      );
