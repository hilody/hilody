import '../lrc_parser.dart';
import '../lyrics.dart';
import '../lyrics_content_hash.dart';
import '../reading/lyrics_reading.dart';
import 'lyrics_candidate.dart';

/// The lines of one stored or fetched online lyrics text, plus any optional
/// transliteration bundled by its plugin.
class OnlineText {
  const OnlineText(this.lines, {required this.synced, this.reading});

  final List<LyricLine> lines;
  final bool synced;

  /// Optional plugin-provided reading aligned to [lines]. Null when none.
  final LyricsReading? reading;
}

/// The first of [synced] and [plain] that parses (through the one LRC
/// parser; the origin it is given is dropped), null when neither does.
OnlineText? parseOnlineText({String? synced, String? plain}) {
  for (final text in [synced, plain]) {
    if (text == null || text.trim().isEmpty) continue;
    final lyrics = parseLyricsText(text, LyricsOrigin.lrc);
    if (lyrics != null) return OnlineText(lyrics.lines, synced: lyrics.synced);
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
