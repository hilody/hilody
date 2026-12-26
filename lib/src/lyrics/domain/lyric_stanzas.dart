import 'lyrics.dart';

/// The longest run of lines that stays one stanza.
const int _longest = 6;

/// A wordless stretch shorter than this only ends the stanza.
const Duration _shortGap = Duration(seconds: 3);

/// The stanza of every line, -1 for a timed empty line. An empty line ends a
/// stanza; a run of more than six lines is also cut at the longest wait among
/// its next six lines, each piece keeping at least two.
List<int> lyricStanzas(List<LyricLine> lines) {
  final stanza = List.filled(lines.length, -1);
  var n = 0;
  var i = 0;
  Duration wait(int at) => lines[at].time - lines[at - 1].time;
  while (i < lines.length) {
    if (lines[i].isGap) {
      i++;
      continue;
    }
    var end = i;
    while (end < lines.length && !lines[end].isGap) {
      end++;
    }
    while (end - i > _longest) {
      final most = end - i - 2 < _longest ? end - i - 2 : _longest;
      var cut = 2;
      var even = true;
      for (var k = 3; k <= most; k++) {
        if (wait(i + k) != wait(i + 2)) even = false;
        if (wait(i + k) > wait(i + cut)) cut = k;
      }
      // No wait stands out: four lines, the usual verse.
      if (even) cut = most < 4 ? most : 4;
      while (cut-- > 0) {
        stanza[i++] = n;
      }
      n++;
    }
    while (i < end) {
      stanza[i++] = n;
    }
    n++;
  }
  return stanza;
}

/// Whether each line stands on the second side: stanzas take turns, and a
/// wordless stretch is no stanza.
List<bool> chatSides(List<int> stanzas) => [
  for (final s in stanzas) s > 0 && s.isOdd,
];

/// Where each line ends: the next later time, null when there is none.
List<Duration?> lyricLineEnds(List<LyricLine> lines) {
  final ends = List<Duration?>.filled(lines.length, null);
  for (var i = lines.length - 2; i >= 0; i--) {
    ends[i] = lines[i + 1].time > lines[i].time
        ? lines[i + 1].time
        : ends[i + 1];
  }
  return ends;
}

/// Whether the empty line [index] is shown: not when the music-only stretch
/// is short, nor when it ends the song.
bool lyricGapShown(List<LyricLine> lines, List<Duration?> ends, int index) {
  final end = ends[index];
  return end != null && end - lines[index].time >= _shortGap;
}

/// The wordless stretch at line [index] that is long enough to be counted,
/// and at -1 the one before the first line; null without one.
({LyricLine line, Duration end})? lyricStretch(
  List<LyricLine> lines,
  int index,
) {
  if (lines.isEmpty || index >= lines.length) return null;
  if (index < 0) {
    const start = LyricLine(Duration.zero, '');
    final first = lines.first.time;
    return lyricGapShown([start], [first], 0)
        ? (line: start, end: first)
        : null;
  }
  if (!lines[index].isGap) return null;
  final ends = lyricLineEnds(lines);
  return lyricGapShown(lines, ends, index)
      ? (line: lines[index], end: ends[index]!)
      : null;
}

/// The line to show while line [active] is the current one. An empty line
/// that is not shown (a short stretch, the end of the song) leaves the line
/// just sung there; -1 before the first.
int lyricShownLine(List<LyricLine> lines, List<Duration?> ends, int active) {
  var i = active;
  while (i >= 0 && lines[i].isGap && !lyricGapShown(lines, ends, i)) {
    i--;
  }
  return i;
}

/// For the first line of every stanza that is sung more than once, which time
/// it is (from 2).
Map<int, int> lyricStanzaRepeats(List<LyricLine> lines, List<int> stanzas) {
  final texts = <int, StringBuffer>{};
  final first = <int, int>{};
  for (var i = 0; i < lines.length; i++) {
    final s = stanzas[i];
    if (s < 0) continue;
    first.putIfAbsent(s, () => i);
    (texts[s] ??= StringBuffer()).writeln(lines[i].text);
  }
  final seen = <String, int>{};
  final repeats = <int, int>{};
  for (final MapEntry(key: s, value: text) in texts.entries) {
    final time = seen.update('$text', (n) => n + 1, ifAbsent: () => 1);
    if (time > 1) repeats[first[s]!] = time;
  }
  return repeats;
}
