import 'radicals.dart';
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
/// - Fewer than 10% Han/kana/Hangul letters among all Unicode letters (digits,
///   punctuation, and whitespace excluded) across the song ⇒ none.
/// - Line with kana ⇒ [ReadingLang.ja]; line with Hangul ⇒ [ReadingLang.ko].
/// - Han-only line ⇒ [ReadingLang.ja] if the song contains any kana; else
///   [trackLanguage] when [languageDetected] is `false` (`jpn` ⇒ ja, `zho` ⇒
///   zh, `kor` ⇒ ko, `yue` ⇒ none); else [ReadingLang.zh].
DetectedReadingScript detectReadingScript(
  Iterable<String> lines, {
  String? trackLanguage,
  bool languageDetected = false,
}) {
  final lineList = lines.toList(growable: false);
  var totalKana = 0;
  var totalHangul = 0;
  var totalHan = 0;
  var totalOtherLetters = 0;

  for (final line in lineList) {
    final c = _countScripts(line);
    totalKana += c.kana;
    totalHangul += c.hangul;
    totalHan += c.han;
    totalOtherLetters += c.otherLetters;
  }

  final cjk = totalKana + totalHangul + totalHan;
  final totalLetters = cjk + totalOtherLetters;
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
      case 'kor':
        return ReadingLang.ko;
    }
  }
  return ReadingLang.zh;
}

typedef _ScriptCounts = ({int kana, int hangul, int han, int otherLetters});

_ScriptCounts _countScripts(String text) {
  var kana = 0;
  var hangul = 0;
  var han = 0;
  var otherLetters = 0;
  for (final rune in text.runes) {
    if (isKanaCodePoint(rune)) {
      kana++;
    } else if (isHangulCodePoint(rune)) {
      hangul++;
    } else if (isHanCodePoint(rune)) {
      han++;
    } else if (_isUnicodeLetter(rune)) {
      otherLetters++;
    }
  }
  return (kana: kana, hangul: hangul, han: han, otherLetters: otherLetters);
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

/// Whether [codePoint] is a combining kana voiced (`U+3099`) or semi-voiced
/// (`U+309A`) sound mark used in NFD-decomposed kana.
bool isKanaCombiningVoiceMark(int codePoint) =>
    codePoint == 0x3099 || codePoint == 0x309A;

/// Whether [codePoint] is a Korean Hangul syllable or jamo.
bool isHangulCodePoint(int codePoint) =>
    (codePoint >= 0xAC00 && codePoint <= 0xD7A3) ||
    (codePoint >= 0x1100 && codePoint <= 0x11FF) ||
    (codePoint >= 0x3131 && codePoint <= 0x318E) ||
    (codePoint >= 0xA960 && codePoint <= 0xA97F) ||
    (codePoint >= 0xD7B0 && codePoint <= 0xD7FF) ||
    (codePoint >= 0xFFA0 && codePoint <= 0xFFDC);

/// Whether [codePoint] is a CJK ideograph (Han/Kanji/Hanja), a radical standing
/// for one, or `々` (U+3005).
bool isHanCodePoint(int codePoint) =>
    codePoint == 0x3005 ||
    radicalIdeograph(codePoint) != null ||
    (codePoint >= 0x4E00 && codePoint <= 0x9FFF) ||
    (codePoint >= 0x3400 && codePoint <= 0x4DBF) ||
    (codePoint >= 0xF900 && codePoint <= 0xFAFF) ||
    (codePoint >= 0x20000 && codePoint <= 0x323AF) ||
    (codePoint >= 0x2F800 && codePoint <= 0x2FA1F);

final RegExp _unicodeLetterRegExp = RegExp(r'\p{L}', unicode: true);

bool _isUnicodeLetter(int rune) {
  if (rune < 0x80) {
    return (rune >= 0x41 && rune <= 0x5A) || (rune >= 0x61 && rune <= 0x7A);
  }
  return _unicodeLetterRegExp.hasMatch(String.fromCharCode(rune));
}
