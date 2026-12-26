import '../../domain/lyric_stanzas.dart';
import '../../domain/lyrics.dart';

/// What the chat style shows around line [index]; worked out once per lyrics.
class ChatLine {
  const ChatLine({
    required this.index,
    this.second = false,
    this.first = false,
    this.header = false,
    this.hidden = false,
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

  /// Which time the whole stanza is sung, on its first line, from 2.
  final int? again;

  /// End of the music-only stretch this empty line starts.
  final Duration? gapEnd;
}

List<ChatLine> chatLines(List<LyricLine> lines) {
  final stanzas = lyricStanzas(lines);
  final sides = chatSides(stanzas);
  final ends = lyricLineEnds(lines);
  final repeats = lyricStanzaRepeats(lines, stanzas);
  final rows = <ChatLine>[];
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].isGap) {
      final shown = lyricGapShown(lines, ends, i);
      rows.add(
        ChatLine(index: i, hidden: !shown, gapEnd: shown ? ends[i] : null),
      );
      continue;
    }
    final first = i == 0 || stanzas[i] != stanzas[i - 1];
    // Not above the first stanza, nor right after a music-only bubble.
    final afterBubble = i > 0 && lines[i - 1].isGap && !rows[i - 1].hidden;
    rows.add(
      ChatLine(
        index: i,
        second: sides[i],
        first: first,
        header: first && stanzas[i] > 0 && !afterBubble,
        again: repeats[i],
      ),
    );
  }
  return rows;
}
