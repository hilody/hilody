import '../../../foundation/text/unsafe_text.dart';
import 'lyrics_candidate.dart';
import 'online_text.dart';
import 'plugin_output.dart';
import 'plugin_reading_reader.dart';

/// Reads the output JSON of `lyrics`: `null` (no lyrics), `{instrumental:
/// true}` (wins over text) or `{data, type?, romanized?, ruby?}`. `type` `lrc`
/// is synced text, `txt` plain text; anything else is synced when the text
/// parses as timed lyrics. A blank `data` is no lyrics (null). Throws
/// [PluginOutputException] for any other shape or a `data` over 1 MiB.
///
/// Malformed or oversized `romanized` (> 512 KiB) or `ruby` (> 512 KiB) fields
/// are dropped while keeping the lyrics.
LyricsBody? readLyricsOutput(String json, {String providerId = ''}) {
  final data = decodePluginOutput(json);
  if (data == null) return null;
  if (data is! Map) {
    throw const PluginOutputException(
      'lyrics output must be an object or null',
    );
  }
  final instrumental = data['instrumental'];
  if (instrumental != null && instrumental is! bool) {
    throw const PluginOutputException('"instrumental" must be a boolean');
  }
  if (instrumental == true) return const LyricsBody(instrumental: true);
  final text = data['data'];
  if (text is! String) {
    throw const PluginOutputException('"data" must be a string');
  }
  final type = data['type'];
  if (type != null && type is! String) {
    throw const PluginOutputException('"type" must be a string');
  }
  if (lyricsTextTooLarge(text)) {
    throw const PluginOutputException('"data" is larger than 1 MiB');
  }
  return lyricsBodyOf(
    text,
    type as String?,
    providerId: providerId,
    rawRomanized: data['romanized'],
    rawRuby: data['ruby'],
  );
}

/// The body of [raw]; null when it is blank. See [readLyricsOutput] for the
/// type and reading rules. Line endings `\r\n`, lone `\r`, `\u2028`, and
/// `\u2029` become `\n`, C0 controls (except `\n` and `\t`) plus DEL and bidi
/// overrides/isolates are removed (preserving LRM/RLM/ALM for RTL lyrics), and
/// synced text that does not read as timed lyrics becomes plain.
LyricsBody? lyricsBodyOf(
  String raw,
  String? type, {
  String providerId = '',
  Object? rawRomanized,
  Object? rawRuby,
}) {
  final text = stripUnsafeLyricsText(raw);
  if (text.trim().isEmpty) return null;
  final wantsSynced = switch (type?.toLowerCase()) {
    'lrc' => true,
    'txt' => false,
    _ => null,
  };
  // Text the LRC parser reads as no line (header tags only, blank timed
  // lines) is no lyrics: kept, it would look like a body and never show.
  // Passing `plain` when `type == 'txt'` keeps `parsed.synced == false` via
  // the exact same rule the DB row mapper uses for `plain_text`.
  final parsed = wantsSynced == false
      ? parseOnlineText(plain: text)
      : parseOnlineText(synced: text);
  if (parsed == null) return null;
  final isSynced = parsed.synced;
  final read = readPluginReading(
    lyrics: parsed,
    providerId: providerId,
    rawRomanized: rawRomanized,
    rawRuby: rawRuby,
  );
  return isSynced
      ? LyricsBody(
          syncedLrc: text,
          wordTimed: parsed.wordTimed,
          romanizedText: read.romanizedText,
          romanizedLanguage: read.romanizedLanguage,
          reading: read.reading,
        )
      : LyricsBody(
          plain: text,
          romanizedText: read.romanizedText,
          romanizedLanguage: read.romanizedLanguage,
          reading: read.reading,
        );
}
