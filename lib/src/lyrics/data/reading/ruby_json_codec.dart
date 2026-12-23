import 'dart:convert';

import 'package:logging/logging.dart';

import '../../../foundation/text/unsafe_text.dart';
import '../../../text/domain/line_reading.dart';
import '../../../text/domain/reading_segment.dart';
import '../../../text/domain/ruby_span.dart';
import '../../domain/online/plugin_output.dart' show exceedsUtf8ByteLimit;
import '../../domain/reading/lyrics_reading.dart';

final _log = Logger('hilody.lyrics.ruby_json');

/// Largest serialized `ruby_json` payload stored in SQLite, in UTF-8 bytes
/// (2 MiB). Separate from the 512 KiB plugin input cap (`maxRubyBytes`) because
/// offset-based spans (`{"start":...,"end":...,"text":...}`) expand beyond
/// 512 KiB for dense segment payloads.
const maxStoredRubyJsonBytes = 2 * 1024 * 1024;

/// Whether [rubyJson] exceeds [maxStoredRubyJsonBytes] in UTF-8 bytes.
bool storedRubyJsonTooLarge(String? rubyJson) =>
    exceedsUtf8ByteLimit(rubyJson, maxStoredRubyJsonBytes);

/// Encodes ruby entries of [byText] (`Map<String, LineReading>`, keyed by
/// trimmed line text) into the JSON stored in `online_lyrics.ruby_json` and
/// `lyrics_pins.ruby_json`.
///
/// Only entries with valid ruby spans (verified via [LineReading.sanitized])
/// are written; returns `null` when none remain or when the encoded payload
/// exceeds [maxStoredRubyJsonBytes] (2 MiB).
String? encodeRubyJson(Map<String, LineReading> byText) {
  if (byText.isEmpty) return null;
  final encoded = <String, Map<String, Object?>>{};
  // Exact trimmed keys take precedence over padded duplicates.
  for (final exactOnly in const [true, false]) {
    for (final entry in byText.entries) {
      final trimmed = entry.key.trim();
      if (trimmed.isEmpty) continue;
      if (exactOnly != (entry.key == trimmed)) continue;
      if (encoded.containsKey(trimmed)) continue;
      final valid = LineReading.sanitized(
        sourceText: trimmed,
        ruby: entry.value.ruby,
      );
      if (!valid.hasRuby) continue;
      encoded[trimmed] = {
        'ruby': [
          for (final span in valid.ruby)
            {'start': span.start, 'end': span.end, 'text': span.text},
        ],
      };
    }
  }
  if (encoded.isEmpty) return null;
  final json = jsonEncode(encoded);
  if (storedRubyJsonTooLarge(json)) {
    _log.warning(
      'Dropped encoded ruby_json exceeding $maxStoredRubyJsonBytes bytes',
    );
    return null;
  }
  return json;
}

/// Encodes the ruby portion of [reading] via [encodeRubyJson]; returns `null`
/// when [reading] is null or carries no valid ruby spans.
String? encodeReadingRubyJson(LyricsReading? reading) =>
    reading == null ? null : encodeRubyJson(reading.byText);

/// Decodes a `ruby_json` column back into `Map<String, LineReading>` keyed by
/// trimmed line text and validated via [LineReading.sanitized].
///
/// Returns an empty unmodifiable map when [raw] is null, blank, over
/// [maxStoredRubyJsonBytes] (2 MiB), or malformed JSON (never throws).
Map<String, LineReading> decodeRubyJson(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const {};
  if (storedRubyJsonTooLarge(raw)) {
    _log.warning(
      'Dropped stored ruby_json exceeding $maxStoredRubyJsonBytes bytes',
    );
    return const {};
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return const {};
  }
  if (decoded is! Map) return const {};

  final result = <String, LineReading>{};
  for (final entry in decoded.entries) {
    final key = entry.key;
    final value = entry.value;
    if (key is! String || value is! Map) continue;
    if (hasUnpairedSurrogate(key)) continue;
    if (unsafeControlAndBidiChars.hasMatch(key)) continue;
    final trimmed = key.trim();
    if (trimmed.isEmpty || result.containsKey(trimmed)) continue;

    final rawDisplayText = value['displayText'];
    if (rawDisplayText != null &&
        (rawDisplayText is! String || hasUnpairedSurrogate(rawDisplayText))) {
      continue;
    }
    final rawText = value['text'];
    if (rawText != null &&
        (rawText is! String || hasUnpairedSurrogate(rawText))) {
      continue;
    }

    final ruby = _decodeRubySpans(value['ruby']);
    if (ruby == null) continue;
    final segments = _decodeSegments(value['segments']);
    if (segments == null) continue;

    final cleanDisplay = rawDisplayText is String
        ? rawDisplayText.replaceAll(unsafeControlAndBidiChars, '')
        : null;
    final cleanText = rawText is String
        ? rawText.replaceAll(unsafeControlAndBidiChars, '').trim()
        : null;

    final sanitized = LineReading.sanitized(
      sourceText: trimmed,
      displayText: cleanDisplay,
      ruby: ruby,
      text: cleanText,
      segments: segments,
    );
    if (!sanitized.isEmpty) {
      result[trimmed] = sanitized;
    }
  }
  return Map<String, LineReading>.unmodifiable(result);
}

/// Encodes whole line readings for `lyrics_readings.lines_json`, keyed by the
/// exact text that was read. Null when there is nothing to keep or the payload
/// is over [maxStoredRubyJsonBytes].
String? encodeReadingLines(Map<String, LineReading> lines) {
  if (lines.isEmpty) return null;
  final json = jsonEncode({
    for (final MapEntry(:key, value: line) in lines.entries)
      key: _lineJson(line),
  });
  return storedRubyJsonTooLarge(json) ? null : json;
}

/// Encodes the reading of one line, for a cache that keeps lines apart.
String encodeLineReading(LineReading line) => jsonEncode(_lineJson(line));

/// Decodes [encodeLineReading] for the text [line]; null when [value] is empty
/// or broken.
LineReading? decodeLineReading(String line, String value) {
  if (value.isEmpty || storedRubyJsonTooLarge(value)) return null;
  try {
    return _readingFrom(line, jsonDecode(value));
  } on FormatException {
    return null;
  }
}

Map<String, Object?> _lineJson(LineReading line) => {
  'ruby': [
    for (final span in line.ruby)
      {'start': span.start, 'end': span.end, 'text': span.text},
  ],
  'text': line.text,
  'segments': [
    for (final s in line.segments)
      {
        'srcStart': s.srcStart,
        'srcEnd': s.srcEnd,
        'readStart': s.readStart,
        'readEnd': s.readEnd,
      },
  ],
};

LineReading? _readingFrom(String source, Object? value) {
  if (value is! Map) return null;
  final ruby = _decodeRubySpans(value['ruby']);
  final segments = _decodeSegments(value['segments']);
  final text = value['text'];
  if (ruby == null || segments == null || text is! String?) return null;
  final line = LineReading.sanitized(
    sourceText: source,
    ruby: ruby,
    text: text,
    segments: segments,
  );
  return line.isEmpty || line.ruby.length != ruby.length ? null : line;
}

/// Decodes [encodeReadingLines]. All or nothing: null when any part is broken,
/// so a damaged row is read again instead of showing part of a song.
Map<String, LineReading>? decodeReadingLines(String raw) {
  if (storedRubyJsonTooLarge(raw)) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, Object?> || decoded.isEmpty) return null;
  final result = <String, LineReading>{};
  for (final MapEntry(:key, :value) in decoded.entries) {
    final line = _readingFrom(key, value);
    if (line == null) return null;
    result[key] = line;
  }
  return Map<String, LineReading>.unmodifiable(result);
}

List<RubySpan>? _decodeRubySpans(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List) return null;
  final spans = <RubySpan>[];
  for (final item in raw) {
    if (item is! Map) return null;
    final start = item['start'];
    final end = item['end'];
    final text = item['text'];
    if (start is! int ||
        end is! int ||
        text is! String ||
        hasUnpairedSurrogate(text)) {
      return null;
    }
    final cleaned = text.replaceAll(unsafeControlAndBidiChars, '').trim();
    spans.add(RubySpan(start: start, end: end, text: cleaned));
  }
  return spans;
}

List<ReadingSegment>? _decodeSegments(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List) return null;
  final segments = <ReadingSegment>[];
  for (final item in raw) {
    if (item is! Map) return null;
    final srcStart = item['srcStart'];
    final srcEnd = item['srcEnd'];
    final readStart = item['readStart'];
    final readEnd = item['readEnd'];
    if (srcStart is! int ||
        srcEnd is! int ||
        readStart is! int ||
        readEnd is! int) {
      return null;
    }
    segments.add(
      ReadingSegment(
        srcStart: srcStart,
        srcEnd: srcEnd,
        readStart: readStart,
        readEnd: readEnd,
      ),
    );
  }
  return segments;
}
