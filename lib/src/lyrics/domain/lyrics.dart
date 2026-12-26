import 'package:collection/collection.dart';

import 'online/online_lyrics_ref.dart';

/// Where a track's lyrics were read from.
enum LyricsOrigin {
  /// Stored in the audio file's tags.
  tag,

  /// A `.lrc` file next to the audio file.
  lrc,

  /// A lyrics plugin's result, found automatically or kept by the user.
  online,
}

/// The one label a lyrics text gets: "Karaoke" (at least one line with a time
/// for each of its words), "Đồng bộ" or "Thường". A label only: scrolling and
/// seeking follow `synced`.
enum LyricsKind {
  karaoke,
  synced,
  plain;

  /// Text that does not follow playback is [plain], whatever its lines hold.
  static LyricsKind of({required bool synced, required bool wordTimed}) =>
      !synced
      ? plain
      : wordTimed
      ? karaoke
      : LyricsKind.synced;
}

/// One timed word of a line: `[from, to)` are UTF-16 offsets into
/// [LyricLine.text] without the blanks around the word; [start] and [end] are
/// absolute times in the track.
class LyricWord {
  const LyricWord(this.start, this.end, this.from, this.to);

  final Duration start;
  final Duration end;
  final int from;
  final int to;

  @override
  bool operator ==(Object other) =>
      other is LyricWord &&
      other.start == start &&
      other.end == end &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(start, end, from, to);

  @override
  String toString() => 'LyricWord($start..$end, $from..$to)';
}

/// One line of lyrics. [time] is when it starts; for plain (unsynchronized)
/// lyrics every line has [Duration.zero].
class LyricLine {
  const LyricLine(this.time, this.text, {this.words = const []});

  final Duration time;

  /// May be empty: a timed blank line marks an instrumental gap.
  final String text;

  /// Word timings; empty when the line has none that can be trusted.
  final List<LyricWord> words;

  bool get isGap => text.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is LyricLine &&
      other.time == time &&
      other.text == text &&
      const ListEquality<LyricWord>().equals(other.words, words);

  @override
  int get hashCode => Object.hash(time, text, words.length);

  @override
  String toString() => 'LyricLine($time, $text)';
}

/// The lyrics of one track: never empty. When [synced], [lines] are sorted by
/// time and follow playback; otherwise they are shown as they are.
class Lyrics {
  const Lyrics({
    required this.lines,
    required this.synced,
    required this.origin,
    this.online,
  }) : assert(
         (origin == LyricsOrigin.online) == (online != null),
         'online lyrics carry their reference, other lyrics do not',
       );

  final List<LyricLine> lines;
  final bool synced;
  final LyricsOrigin origin;

  /// Where the lyrics came from; set exactly for [LyricsOrigin.online].
  final OnlineLyricsRef? online;

  LyricsKind get kind => LyricsKind.of(
    synced: synced,
    wordTimed: lines.any((line) => line.words.isNotEmpty),
  );

  /// Index of the line being sung at [position]: the last line starting at
  /// or before it, `-1` before the first line or when not [synced].
  int lineAt(Duration position) {
    if (!synced) return -1;
    var low = 0;
    var high = lines.length - 1;
    var found = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].time <= position) {
        found = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return found;
  }

  /// Total characters of line text; the loader's cache budget counts it.
  int get textLength {
    var n = 0;
    for (final line in lines) {
      n += line.text.length;
    }
    return n;
  }

  @override
  bool operator ==(Object other) =>
      other is Lyrics &&
      other.synced == synced &&
      other.origin == origin &&
      other.online == online &&
      const ListEquality<LyricLine>().equals(other.lines, lines);

  @override
  int get hashCode => Object.hash(synced, origin, online, lines.length);

  @override
  String toString() =>
      'Lyrics(${lines.length} lines, synced: $synced, ${origin.name})';
}
