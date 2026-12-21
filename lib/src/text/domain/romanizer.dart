import '../../foundation/async/cancel_token.dart';
import 'line_reading.dart';

/// Languages supported by the on-device transliteration engine.
enum ReadingLang {
  ja('ja'),
  zh('zh'),
  ko('ko');

  const ReadingLang(this.bcp47);

  /// BCP 47 primary language subtag.
  final String bcp47;

  /// Whether on-device reading of kanji/hanzi requires a downloaded dictionary.
  /// Korean hangul and Japanese kana work without a dictionary.
  bool get needsDictionary => this == ReadingLang.ja || this == ReadingLang.zh;
}

/// All readings share the same dictionary snapshot. Korean and kana-only
/// fallback batches have [usedDictionary] set to false.
class ReadingBatch {
  const ReadingBatch({required this.lines, required this.usedDictionary});

  static const empty = ReadingBatch(lines: {}, usedDictionary: false);

  final Map<String, LineReading> lines;
  final bool usedDictionary;
}

/// On-device romanizer / furigana / pinyin engine contract.
abstract interface class Romanizer {
  /// Produces readings for [texts] in [lang], keyed by the exact input string.
  /// Lines without a reading are omitted from the returned map.
  /// Throws when the native engine rejects the batch (too large, dictionary
  /// failure): callers keep showing the lyrics without readings.
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  });
}
