import '../../domain/lyric_stanzas.dart';
import '../../domain/lyrics.dart';

/// Where a line stands against the one being sung.
enum LyricPhase { past, current, upcoming }

/// The translation of a line, set apart as the answer to it.
class LyricReply {
  const LyricReply({
    required this.text,
    required this.original,
    required this.size,
    this.rtl = false,
  });

  final String text;

  /// The line as it is shown, for the one label of the two.
  final String original;

  /// Font size of the reply.
  final double size;
  final bool rtl;
}

/// What a style that shows stanzas knows about line [index]; worked out once
/// per lyrics.
class LyricRow {
  const LyricRow({
    required this.index,
    this.second = false,
    this.first = false,
    this.header = false,
    this.hidden = false,
    this.last = false,
    this.again,
    this.gapEnd,
  });

  final int index;

  /// The second voice: its own colour, on the right when the sides show.
  final bool second;

  /// First line of a stanza: it has the picture.
  final bool first;

  /// Whether the time stands above the bubble.
  final bool header;

  /// An empty line with no row of its own.
  final bool hidden;

  /// No row is shown after this one.
  final bool last;

  /// Which time the whole stanza is sung, on its first line, from 2.
  final int? again;

  /// End of the music-only stretch this empty line starts.
  final Duration? gapEnd;
}

List<LyricRow> lyricRows(List<LyricLine> lines) {
  final stanzas = lyricStanzas(lines);
  final sides = chatSides(stanzas);
  final ends = lyricLineEnds(lines);
  final repeats = lyricStanzaRepeats(lines, stanzas);
  final rows = <LyricRow>[];
  var last = lines.length - 1;
  while (last >= 0 && lines[last].isGap && !lyricGapShown(lines, ends, last)) {
    last--;
  }
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].isGap) {
      final shown = lyricGapShown(lines, ends, i);
      rows.add(
        LyricRow(
          index: i,
          hidden: !shown,
          last: i == last,
          gapEnd: shown ? ends[i] : null,
        ),
      );
      continue;
    }
    final first = i == 0 || stanzas[i] != stanzas[i - 1];
    // Not above the first stanza, nor right after a music-only bubble.
    final afterBubble = i > 0 && lines[i - 1].isGap && !rows[i - 1].hidden;
    rows.add(
      LyricRow(
        index: i,
        second: sides[i],
        first: first,
        last: i == last,
        header: first && stanzas[i] > 0 && !afterBubble,
        again: repeats[i],
      ),
    );
  }
  return rows;
}
