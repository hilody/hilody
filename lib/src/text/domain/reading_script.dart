import 'romanizer.dart';

/// Script-based language detection result for a song and its individual lines.
class DetectedReadingScript {
  const DetectedReadingScript({
    required this.songLanguage,
    required this.lineLanguages,
  });

  /// Dominant reading language for the whole song, or `null` when the song
  /// should not be transliterated on device.
  final ReadingLang? songLanguage;

  /// Reading language per unique transliterable line text. Empty when
  /// [songLanguage] is `null`. Lines without CJK/kana/hangul (e.g. English
  /// verses in a Korean song) are omitted.
  final Map<String, ReadingLang> lineLanguages;

  /// Reading language for [lineText], or `null` if it should not be romanized.
  ReadingLang? languageFor(String lineText) => lineLanguages[lineText];
}

/// Detects the song-level and per-line reading languages from [lines] using
/// Unicode script blocks and (only when [languageDetected] is `false`) the
/// ISO 639-3 [trackLanguage] tag. Never uses track titles.
///
/// Rules (T7):
/// - Fewer than 10% non-Latin CJK/kana/hangul letters across the song ⇒ none.
/// - Line with kana ⇒ [ReadingLang.ja]; line with Hangul ⇒ [ReadingLang.ko].
/// - Han-only line ⇒ [ReadingLang.ja] if the song contains any kana; else
///   [trackLanguage] when [languageDetected] is `false` (`jpn` ⇒ ja, `zho` ⇒
///   zh, `yue` ⇒ none); else [ReadingLang.zh].
DetectedReadingScript detectReadingScript(
  Iterable<String> lines, {
  String? trackLanguage,
  bool languageDetected = false,
}) {
  final lineList = lines.toList(growable: false);
  var totalKana = 0;
  var totalHangul = 0;
  var totalHan = 0;
  var totalLatin = 0;
  var totalOther = 0;

  for (final line in lineList) {
    final c = _countScripts(line);
    totalKana += c.kana;
    totalHangul += c.hangul;
    totalHan += c.han;
    totalLatin += c.latin;
    totalOther += c.otherNonLatin;
  }

  final cjk = totalKana + totalHangul + totalHan;
  final totalLetters = cjk + totalLatin + totalOther;
  if (cjk == 0 || totalLetters == 0 || cjk * 10 < totalLetters) {
    return const DetectedReadingScript(songLanguage: null, lineLanguages: {});
  }

  final songHasKana = totalKana > 0;
  final ReadingLang? songLang;
  if (totalKana > 0 && totalHangul == 0) {
    songLang = ReadingLang.ja;
  } else if (totalHangul > 0 && totalKana == 0) {
    songLang = ReadingLang.ko;
  } else if (totalKana > 0 && totalHangul > 0) {
    songLang = totalKana >= totalHangul ? ReadingLang.ja : ReadingLang.ko;
  } else {
    songLang = _hanFallback(
      trackLanguage: trackLanguage,
      languageDetected: languageDetected,
    );
  }

  if (songLang == null) {
    return const DetectedReadingScript(songLanguage: null, lineLanguages: {});
  }

  final perLine = <String, ReadingLang>{};
  for (final line in lineList) {
    if (perLine.containsKey(line)) continue;
    final lang = detectLineReadingLang(
      line,
      songHasKana: songHasKana,
      trackLanguage: trackLanguage,
      languageDetected: languageDetected,
    );
    if (lang != null) {
      perLine[line] = lang;
    }
  }

  return DetectedReadingScript(
    songLanguage: songLang,
    lineLanguages: Map<String, ReadingLang>.unmodifiable(perLine),
  );
}

/// Detects only the song-level reading language for [lines].
ReadingLang? detectSongReadingLang(
  Iterable<String> lines, {
  String? trackLanguage,
  bool languageDetected = false,
}) => detectReadingScript(
  lines,
  trackLanguage: trackLanguage,
  languageDetected: languageDetected,
).songLanguage;

/// Detects the reading language for a single [line], given whether the whole
/// song contains kana ([songHasKana]) and optional track tag metadata.
ReadingLang? detectLineReadingLang(
  String line, {
  bool songHasKana = false,
  String? trackLanguage,
  bool languageDetected = false,
}) {
  final c = _countScripts(line);
  if (c.kana > 0 && c.hangul == 0) return ReadingLang.ja;
  if (c.hangul > 0 && c.kana == 0) return ReadingLang.ko;
  if (c.kana > 0 && c.hangul > 0) {
    return c.kana >= c.hangul ? ReadingLang.ja : ReadingLang.ko;
  }
  if (c.han > 0) {
    if (songHasKana) return ReadingLang.ja;
    return _hanFallback(
      trackLanguage: trackLanguage,
      languageDetected: languageDetected,
    );
  }
  return null;
}

ReadingLang? _hanFallback({
  required String? trackLanguage,
  required bool languageDetected,
}) {
  if (!languageDetected && trackLanguage != null) {
    switch (trackLanguage.trim().toLowerCase()) {
      case 'jpn':
        return ReadingLang.ja;
      case 'yue':
        return null;
      case 'zho':
        return ReadingLang.zh;
    }
  }
  return ReadingLang.zh;
}

typedef _ScriptCounts = ({
  int kana,
  int hangul,
  int han,
  int latin,
  int otherNonLatin,
});

_ScriptCounts _countScripts(String text) {
  var kana = 0;
  var hangul = 0;
  var han = 0;
  var latin = 0;
  var other = 0;
  for (final rune in text.runes) {
    if (isKanaCodePoint(rune)) {
      kana++;
    } else if (isHangulCodePoint(rune)) {
      hangul++;
    } else if (isHanCodePoint(rune)) {
      han++;
    } else if (_isLatinLetter(rune)) {
      latin++;
    } else if (_isOtherNonLatinLetter(rune)) {
      other++;
    }
  }
  return (
    kana: kana,
    hangul: hangul,
    han: han,
    latin: latin,
    otherNonLatin: other,
  );
}

/// Whether [codePoint] is a Japanese Hiragana or Katakana character (including
/// halfwidth katakana and prolonged sound mark `ー`).
bool isKanaCodePoint(int codePoint) =>
    (codePoint >= 0x3041 && codePoint <= 0x3096) ||
    (codePoint >= 0x309D && codePoint <= 0x309F) ||
    (codePoint >= 0x30A1 && codePoint <= 0x30FA) ||
    (codePoint >= 0x30FC && codePoint <= 0x30FF) ||
    (codePoint >= 0x31F0 && codePoint <= 0x31FF) ||
    (codePoint >= 0xFF66 && codePoint <= 0xFF9F) ||
    (codePoint >= 0x1B000 && codePoint <= 0x1B16F);

/// Whether [codePoint] is a Korean Hangul syllable or jamo.
bool isHangulCodePoint(int codePoint) =>
    (codePoint >= 0xAC00 && codePoint <= 0xD7A3) ||
    (codePoint >= 0x1100 && codePoint <= 0x11FF) ||
    (codePoint >= 0x3131 && codePoint <= 0x318E) ||
    (codePoint >= 0xA960 && codePoint <= 0xA97F) ||
    (codePoint >= 0xD7B0 && codePoint <= 0xD7FF) ||
    (codePoint >= 0xFFA0 && codePoint <= 0xFFDC);

/// Whether [codePoint] is a CJK ideograph (Han/Kanji/Hanja) or `々` (U+3005).
bool isHanCodePoint(int codePoint) =>
    codePoint == 0x3005 ||
    (codePoint >= 0x4E00 && codePoint <= 0x9FFF) ||
    (codePoint >= 0x3400 && codePoint <= 0x4DBF) ||
    (codePoint >= 0xF900 && codePoint <= 0xFAFF) ||
    (codePoint >= 0x20000 && codePoint <= 0x323AF) ||
    (codePoint >= 0x2F800 && codePoint <= 0x2FA1F);

bool _isLatinLetter(int rune) =>
    (rune >= 0x0041 && rune <= 0x005A) ||
    (rune >= 0x0061 && rune <= 0x007A) ||
    (rune >= 0x00C0 && rune <= 0x00D6) ||
    (rune >= 0x00D8 && rune <= 0x00F6) ||
    (rune >= 0x00F8 && rune <= 0x00FF) ||
    (rune >= 0x0100 && rune <= 0x024F) ||
    (rune >= 0x1E00 && rune <= 0x1EFF) ||
    (rune >= 0xFF21 && rune <= 0xFF3A) ||
    (rune >= 0xFF41 && rune <= 0xFF5A);

bool _isOtherNonLatinLetter(int rune) =>
    (rune >= 0x0370 && rune <= 0x03FF) || // Greek
    (rune >= 0x0400 && rune <= 0x052F) || // Cyrillic
    (rune >= 0x0590 && rune <= 0x05FF) || // Hebrew
    (rune >= 0x0600 && rune <= 0x06FF) || // Arabic
    (rune >= 0x0900 && rune <= 0x097F) || // Devanagari
    (rune >= 0x0E00 && rune <= 0x0E7F); // Thai
