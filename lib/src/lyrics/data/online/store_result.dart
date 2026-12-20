import 'package:logging/logging.dart';

import '../../domain/online/online_text.dart';
import '../../domain/online/plugin_output.dart'
    show lyricsTextTooLarge, romanizedTextTooLarge;
import '../lyrics_parse_jobs.dart';
import '../reading/ruby_json_codec.dart'
    show maxStoredRubyJsonBytes, storedRubyJsonTooLarge;

export '../../domain/online/plugin_output.dart'
    show lyricsTextTooLarge, romanizedTextTooLarge;
export '../reading/ruby_json_codec.dart'
    show maxStoredRubyJsonBytes, storedRubyJsonTooLarge;

final _log = Logger('hilody.lyrics.store');

/// What a write to the online lyrics tables did.
enum StoreResult {
  /// The row is written.
  stored,

  /// Nothing was written: the track no longer exists, or the data is not
  /// storable (no text and not instrumental, a text over 1 MiB). Never an
  /// exception: the track may be collected while a lookup is running.
  notStored,
}

/// Validated lyrics and optional plugin reading columns ready to write inside
/// a database transaction without parsing on the UI isolate.
class PreparedLyricsPayload {
  const PreparedLyricsPayload({
    this.syncedText,
    this.plainText,
    this.instrumental = false,
    this.romanizedText,
    this.romanizedLanguage,
    this.rubyJson,
  });

  final String? syncedText;
  final String? plainText;
  final bool instrumental;
  final String? romanizedText;
  final String? romanizedLanguage;
  final String? rubyJson;

  bool get isUsable => syncedText != null || plainText != null || instrumental;
}

/// [text] as it is stored: null when blank.
String? storableText(String? text) =>
    text == null || text.trim().isEmpty ? null : text;

/// [text] as it is stored: null when blank, over 1 MiB, or when the LRC parser
/// reads no line in it (header tags only), which could never be shown.
///
/// The size cap is enforced before parsing so oversized text is never parsed.
String? storableLyrics(String? text) {
  final t = storableText(text);
  if (t == null || lyricsTextTooLarge(t)) return null;
  return parseOnlineText(synced: t) == null ? null : t;
}

/// Enforces size limits first and validates [syncedText] / [plainText] (using
/// [run] off the calling isolate when their combined length exceeds
/// [lyricsIsolateThreshold]). Returns `null` when the payload cannot be stored.
///
/// Oversized `romanizedText` (> 512 KiB) or `rubyJson` (>
/// [maxStoredRubyJsonBytes], 2 MiB) are dropped while keeping the lyrics.
/// Instrumental-only rows never keep reading columns.
Future<PreparedLyricsPayload?> prepareLyricsPayload({
  String? syncedText,
  String? plainText,
  bool instrumental = false,
  String? romanizedText,
  String? romanizedLanguage,
  String? rubyJson,
  IsolateRunner run = runInIsolate,
}) async {
  // Enforce the 1 MiB cap before any parse.
  if (lyricsTextTooLarge(syncedText) || lyricsTextTooLarge(plainText)) {
    return null;
  }

  final rawSynced = storableText(syncedText);
  final rawPlain = storableText(plainText);
  final (String? synced, String? plain) = await _validateLyricsPair(
    rawSynced,
    rawPlain,
    run,
  );
  if (synced == null && plain == null && !instrumental) return null;

  if (synced == null && plain == null) {
    return PreparedLyricsPayload(instrumental: instrumental);
  }

  final cleanRom = storableText(romanizedText);
  final keptRom = cleanRom != null && !romanizedTextTooLarge(cleanRom)
      ? cleanRom
      : null;
  final cleanRuby = storableText(rubyJson);
  String? keptRuby;
  if (cleanRuby != null) {
    if (storedRubyJsonTooLarge(cleanRuby)) {
      _log.warning(
        'Dropped ruby_json exceeding $maxStoredRubyJsonBytes bytes during store',
      );
    } else {
      keptRuby = cleanRuby;
    }
  }
  final keptLang = (keptRom != null || keptRuby != null)
      ? storableText(romanizedLanguage)
      : null;

  return PreparedLyricsPayload(
    syncedText: synced,
    plainText: plain,
    instrumental: instrumental,
    romanizedText: keptRom,
    romanizedLanguage: keptLang,
    rubyJson: keptRuby,
  );
}

// Top-level so Isolate.run never captures any instance state.
(String?, String?) _validatePairSync(String? synced, String? plain) =>
    (storableLyrics(synced), storableLyrics(plain));

Future<(String?, String?)> _validateLyricsPair(
  String? synced,
  String? plain,
  IsolateRunner run,
) {
  if (synced == null && plain == null) return Future.value((null, null));
  final size = (synced?.length ?? 0) + (plain?.length ?? 0);
  return size > lyricsIsolateThreshold
      ? run(() => _validatePairSync(synced, plain))
      : Future.value(_validatePairSync(synced, plain));
}
