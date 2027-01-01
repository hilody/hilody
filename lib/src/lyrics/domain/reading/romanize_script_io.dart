import 'dart:convert';

import '../../../foundation/text/unsafe_text.dart';
import '../../../text/domain/line_reading.dart';
import '../../../text/domain/reading_script.dart';
import '../../../text/domain/ruby_span.dart';
import '../online/plugin_reading_reader.dart' show joinRubySegments;
import '../translation/translate_input.dart' show cappedContext;
import 'ruby_coverage.dart';

/// The JSON input of one `romanize.lines` run: the chunk [lines], their language
/// [from] (`ja`, `zh`, `ko`) and every line sent for the song as context. No
/// title or artist.
Map<String, Object?> buildRomanizeInput(
  List<String> lines,
  String from, {
  List<String>? allLines,
}) => {
  'lines': lines,
  'from': from,
  'ruby': from != 'ko',
  'song': {'lyrics': cappedContext((allLines ?? lines).join('\n'))},
};

/// The result of checking one `romanize.lines` answer.
sealed class RomanizeOutput {
  const RomanizeOutput();
}

final class RomanizeLines extends RomanizeOutput {
  const RomanizeLines(this.lines);

  /// Sent line to its checked reading; null when the line was unusable.
  final Map<String, LineReading?> lines;
}

/// [reason] is a fixed text with no lyric content, safe for the log.
final class RomanizeRejected extends RomanizeOutput {
  const RomanizeRejected(this.reason);

  final String reason;
}

/// A chunk shorter than this is never refused for its bad lines: a last chunk
/// of one bad line would fail, and be billed again, on every open.
const _minLinesToReject = 4;

/// Reads the output of a `romanize.lines` run for the [sent] lines. Never throws,
/// whatever [json] holds.
RomanizeOutput readRomanizeOutput(String json, List<String> sent, String from) {
  final Object? data;
  try {
    data = jsonDecode(json);
  } catch (_) {
    return const RomanizeRejected('not valid JSON');
  }
  if (data is! List) return const RomanizeRejected('not an array');
  if (data.length != sent.length) {
    return const RomanizeRejected('wrong item count');
  }
  final lines = <String, LineReading?>{
    for (var i = 0; i < sent.length; i++)
      sent[i]: _readLine(data[i], sent[i], from),
  };
  final bad = lines.values.where((l) => l == null).length;
  if (sent.length >= _minLinesToReject && bad * 2 > sent.length) {
    return const RomanizeRejected('mostly unusable');
  }
  return RomanizeLines(lines);
}

final _breaks = RegExp(r'[\r\n\t\u0085\u2028\u2029]+');

LineReading? _readLine(Object? item, String source, String from) {
  if (item is! Map) return null;
  final raw = item['text'];
  // On the raw string: stripping could join two lone halves into a pair.
  if (raw is! String || hasUnpairedSurrogate(raw)) return null;
  final text = raw
      .replaceAll(_breaks, ' ')
      .replaceAll(unsafeControlAndBidiChars, '')
      .trim();
  if (text.length > 8 * source.length + 200 || !_isLatin(text, source)) {
    return null;
  }
  // Korean has no ruby: its segments are not read.
  final segments = from == 'ko' ? null : item['segments'];
  if (segments == null) return LineReading(text: text);

  if (segments is! List) return null;
  final parts = <({String text, String? ruby})>[];
  var brokenRuby = false;
  for (final segment in segments) {
    if (segment is! Map) return null;
    final part = segment['text'];
    final ruby = segment['ruby'];
    if (part is! String || ruby is! String?) return null;
    brokenRuby |= ruby != null && hasUnpairedSurrogate(ruby);
    parts.add((text: part, ruby: ruby));
  }
  final joined = joinRubySegments(parts);
  // Segments of another text: the answer has most likely slipped a line.
  if (joined == null || joined.text != source) return null;
  return LineReading.sanitized(
    sourceText: source,
    ruby: !brokenRuby && _rubyUsable(joined.spans, source, from)
        ? joined.spans
        : const [],
    text: text,
  );
}

// All or nothing: the on-device engine fills a line without ruby.
bool _rubyUsable(List<RubySpan> spans, String source, String from) =>
    spans.every((span) {
      final base = source.substring(span.start, span.end);
      if (!_isRubyBase(base) || span.text.length > 8 * base.length + 8) {
        return false;
      }
      return from == 'ja' ? _isKana(span.text) : _isLatin(span.text, base);
    }) &&
    allHanCoveredByRuby(source, spans);

// A combining voice mark needs a kana to sit on.
bool _isKana(String ruby) {
  var afterKana = false;
  for (final r in ruby.runes) {
    final kana = isKanaCodePoint(r);
    if (!kana && !(afterKana && isKanaCombiningVoiceMark(r))) return false;
    afterKana = kana;
  }
  return true;
}

final _digit = RegExp(r'\p{Nd}', unicode: true);

/// Han, 々, 〇, 〆, ヶ, ヵ and digits, with at least one Han, 〇 or 〆.
bool _isRubyBase(String base) {
  var han = false;
  for (final r in base.runes) {
    // 々 repeats a character: allowed, never the one the base needs.
    if (r == 0x3005) continue;
    if (isHanCodePoint(r) || r == 0x3007 || r == 0x3006) {
      han = true;
    } else if (r != 0x30F6 &&
        r != 0x30F5 &&
        !_digit.hasMatch(String.fromCharCode(r))) {
      return false;
    }
  }
  return han;
}

final _letter = RegExp(r'\p{L}', unicode: true);
final _number = RegExp(r'\p{N}', unicode: true);
final _latin = RegExp(r'\p{Script=Latin}', unicode: true);
final _fullwidthDigit = RegExp('[０-９]');

String _asciiDigits(String s) => s.replaceAllMapped(
  _fullwidthDigit,
  (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xFEE0),
);

/// Whether [text] reads as a Latin reading of [source]: a Latin letter, no
/// other letter or digit that [source] does not hold itself, in either case
/// (never Han, 〆, 〇, kana or Hangul). A shape rule: it cannot tell a
/// translation from a reading.
bool _isLatin(String text, String source) {
  // Sets: a scan of [source] per character would be quadratic.
  final digits = _asciiDigits(source).runes.toSet();
  final held = source.toLowerCase().runes.toSet();
  var latin = false;
  for (final r in text.runes) {
    // 〆 and 〇 pass as a letter or digit of the source, but are not Latin.
    if (r == 0x3006 || r == 0x3007) return false;
    final char = String.fromCharCode(r);
    if (_letter.hasMatch(char)) {
      if (_latin.hasMatch(char)) {
        latin = true;
      } else if (r != 0x02BB &&
          r != 0x02BC &&
          (!held.containsAll(char.toLowerCase().runes) ||
              isHanCodePoint(r) ||
              isKanaCodePoint(r) ||
              isHangulCodePoint(r))) {
        return false;
      }
    } else if (_number.hasMatch(char) &&
        !digits.contains(_asciiDigits(char).runes.single)) {
      return false;
    }
  }
  return latin;
}
