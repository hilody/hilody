import '../lrc_parser.dart';
import '../lyrics.dart';
import '../lyrics_content_hash.dart';
import '../reading/lyrics_reading.dart';
import 'lyrics_candidate.dart';

/// The lines of one stored or fetched online lyrics text, plus any optional
/// transliteration bundled by its plugin.
class OnlineText {
  const OnlineText(
    this.lines, {
    required this.synced,
    this.timedPlainText = false,
    this.reading,
  });

  final List<LyricLine> lines;
  final bool synced;

  /// The txt parser sorted timed rows even though playback is unsynced.
  final bool timedPlainText;

  /// Optional plugin-provided reading aligned to [lines]. Null when none.
  final LyricsReading? reading;

  /// At least one line has a time for each of its words.
  bool get wordTimed => lines.any((line) => line.words.isNotEmpty);

  LyricsKind get kind => LyricsKind.of(synced: synced, wordTimed: wordTimed);
}

/// Parses stored or fetched online lyrics: [synced] is parsed as timed LRC
/// (falling back to plain when it has no timestamps), while [plain] is always
/// returned with `synced: false` even if its text contains LRC-looking
/// timestamps. Returns null when neither parses to any line.
OnlineText? parseOnlineText({String? synced, String? plain}) {
  if (synced != null && synced.trim().isNotEmpty) {
    final lyrics = parseLyricsText(synced, LyricsOrigin.lrc);
    if (lyrics != null) return OnlineText(lyrics.lines, synced: lyrics.synced);
  }
  if (plain != null && plain.trim().isNotEmpty) {
    final lyrics = parseLyricsText(plain, LyricsOrigin.lrc);
    if (lyrics != null) {
      return OnlineText(
        lyrics.lines,
        synced: false,
        timedPlainText: lyrics.synced,
      );
    }
  }
  return null;
}

/// The content hash of [candidate]'s text; null for an instrumental result
/// or one without usable text (a result that came without a body has no hash
/// until its body is fetched).
String? candidateContentHash(LyricsCandidate candidate) {
  final body = candidate.body;
  if (body == null || body.instrumental) return null;
  final text = parseOnlineText(synced: body.syncedLrc, plain: body.plain);
  return text == null ? null : lyricsContentHash(text.lines);
}
