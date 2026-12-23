import 'package:logging/logging.dart';

import '../../../foundation/text/unsafe_text.dart';
import '../../../text/domain/line_reading.dart';
import '../../../text/domain/reading_script.dart';
import '../../../text/domain/ruby_span.dart';
import '../lrc_parser.dart';
import '../lyrics.dart';
import '../reading/lyrics_reading.dart';
import 'online_text.dart';
import 'plugin_output.dart';

final _log = Logger('hilody.lyrics.plugin_reading');

// BCP 47 language tag (e.g. `ja`, `ja-Latn`, `zh-Latn-pinyin`, `ko-Latn`).
final _bcp47Tag = RegExp(r'^[A-Za-z]{2,3}(-[A-Za-z0-9]{1,8}){0,3}$');

// Valid T9 ruby shape nests 4 containers (List -> Map -> List -> Map -> leaf);
// any deeper plugin reading tree is rejected without recursing further.
const _maxReadingJsonDepth = 8;

/// Parsed plugin reading output alongside the raw values kept for DB storage.
typedef PluginReadingRead = ({
  String? romanizedText,
  String? romanizedLanguage,
  LyricsReading? reading,
});

const PluginReadingRead _emptyReading = (
  romanizedText: null,
  romanizedLanguage: null,
  reading: null,
);

/// Aligns cleaned [romanizedData] to [lyrics] lines, keyed by trimmed lyric
/// line text.
///
/// - Synced lyrics with timed LRC [romanizedData]: pairs lines by exact
///   timestamp (consuming repeated timestamps in order). Returns empty if no
///   timestamp matches.
/// - Synced lyrics with untimed (plain) [romanizedData], or plain lyrics:
///   requires the exact same number of non-empty lines and pairs them in order;
///   any mismatch drops the entire romanized part (returns empty).
Map<String, String> alignRomanizedLines({
  required OnlineText lyrics,
  required String romanizedData,
}) {
  if (lyrics.synced) {
    final romParsed = parseLyricsText(romanizedData, LyricsOrigin.lrc);
    if (romParsed == null) return const {};
    if (romParsed.synced) {
      final byTime = <Duration, List<String>>{};
      for (final line in romParsed.lines) {
        final text = line.text.trim();
        if (text.isEmpty) continue;
        (byTime[line.time] ??= <String>[]).add(text);
      }
      if (byTime.isEmpty) return const {};
      final used = <Duration, int>{};
      final aligned = <String, String>{};
      for (final line in lyrics.lines) {
        final key = line.text.trim();
        if (key.isEmpty) continue;
        final list = byTime[line.time];
        if (list == null) continue;
        final idx = used[line.time] ?? 0;
        if (idx >= list.length) continue;
        used[line.time] = idx + 1;
        aligned.putIfAbsent(key, () => list[idx]);
      }
      return aligned;
    }
  }

  final lyricLines = [
    for (final line in lyrics.lines)
      if (line.text.trim().isNotEmpty) line.text.trim(),
  ];
  // A forced txt display can still have sorted, expanded LRC rows.
  final timedTxt = lyrics.timedPlainText
      ? parseLyricsText(romanizedData, LyricsOrigin.lrc)
      : null;
  final rows = timedTxt != null
      ? timedTxt.lines.map((line) => line.text.trim())
      : romanizedData
            .split('\n')
            .map(
              (row) =>
                  lyrics.synced ? row.trim() : stripLeadingLrcTimeTags(row),
            );
  final romLines = rows.where((line) => line.isNotEmpty).toList();
  if (lyricLines.isEmpty || romLines.length != lyricLines.length) {
    return const {};
  }
  final aligned = <String, String>{};
  for (var i = 0; i < lyricLines.length; i++) {
    aligned.putIfAbsent(lyricLines[i], () => romLines[i]);
  }
  return aligned;
}

/// Cleans multiline romanized text using the strict plugin reading filter;
/// returns null if it contains unpaired UTF-16 surrogates or becomes blank.
String? cleanPluginRomanizedText(String raw) {
  if (hasUnpairedSurrogate(raw)) return null;
  final cleaned = stripUnsafeReadingMultilineText(raw);
  return cleaned.trim().isEmpty ? null : cleaned;
}

/// Cleans and validates an optional BCP 47 language tag; returns null when
/// absent, blank, containing unpaired surrogates, or not a valid BCP 47 tag.
String? cleanPluginLanguageTag(String? raw) {
  if (raw == null || hasUnpairedSurrogate(raw)) return null;
  final cleaned = raw.replaceAll(unsafeControlAndBidiChars, '').trim();
  if (cleaned.isEmpty || cleaned.length > 35 || !_bcp47Tag.hasMatch(cleaned)) {
    return null;
  }
  return cleaned;
}

/// Builds a sanitized [LyricsReading] by combining aligned romanized lines and
/// decoded ruby lines for [lyrics].
///
/// Only keys matching an actual trimmed non-empty line in [lyrics] are kept,
/// and all reading text/ruby labels are filtered with the plugin control/bidi
/// and surrogate rules. Returns `null` when no usable line remains. Falls back
/// to T7 script detection when [declaredLanguage] is null or blank.
LyricsReading? buildPluginLyricsReading({
  required OnlineText lyrics,
  required String providerId,
  String? pluginName,
  String? declaredLanguage,
  Map<String, String> romanizedByText = const {},
  Map<String, LineReading> rubyByText = const {},
}) {
  final keys = <String>{...romanizedByText.keys, ...rubyByText.keys};
  if (keys.isEmpty) return null;
  final lyricLines = <String>{
    for (final line in lyrics.lines)
      if (line.text.trim().isNotEmpty) line.text.trim(),
  };
  if (lyricLines.isEmpty) return null;

  final byText = <String, LineReading>{};
  for (final key in keys) {
    final trimmed = key.trim();
    if (trimmed.isEmpty || !lyricLines.contains(trimmed)) continue;

    final rawRom = romanizedByText[key];
    String? cleanRom;
    if (rawRom != null && !hasUnpairedSurrogate(rawRom)) {
      final stripped = rawRom.replaceAll(unsafeControlAndBidiChars, '').trim();
      if (stripped.isNotEmpty) cleanRom = stripped;
    }

    final rawRuby = rubyByText[key]?.ruby ?? const <RubySpan>[];
    final cleanRuby = _cleanRubySpans(rawRuby);

    final line = LineReading.sanitized(
      sourceText: trimmed,
      ruby: cleanRuby,
      text: cleanRom,
    );
    if (!line.isEmpty) {
      byText.putIfAbsent(trimmed, () => line);
    }
  }
  if (byText.isEmpty) return null;
  final lang = _resolveReadingLanguage(
    cleanPluginLanguageTag(declaredLanguage),
    lyrics,
  );
  return LyricsReading(
    source: PluginReadingSource(installId: providerId, pluginName: pluginName),
    language: lang,
    byText: byText,
  );
}

List<RubySpan> _cleanRubySpans(List<RubySpan> spans) {
  if (spans.isEmpty) return const [];
  final out = <RubySpan>[];
  for (final span in spans) {
    if (hasUnpairedSurrogate(span.text)) return const [];
    final cleaned = span.text.replaceAll(unsafeControlAndBidiChars, '').trim();
    if (cleaned.isEmpty) return const [];
    out.add(RubySpan(start: span.start, end: span.end, text: cleaned));
  }
  return out;
}

/// Reads optional `romanized` and `ruby` fields from a plugin `lyrics` or
/// inline `search` object for already-parsed [lyrics].
///
/// Malformed, oversized, or throwing reading parts are dropped while keeping
/// the lyrics (and any other valid reading part); unexpected errors are caught
/// and logged on a single line.
PluginReadingRead readPluginReading({
  required OnlineText lyrics,
  required String providerId,
  Object? rawRomanized,
  Object? rawRuby,
}) {
  try {
    final rom = _safeReadRomanized(rawRomanized, lyrics);
    final rubyByText = _safeReadRuby(rawRuby, lyrics);
    if (rom == null && rubyByText.isEmpty) return _emptyReading;

    final reading = buildPluginLyricsReading(
      lyrics: lyrics,
      providerId: providerId,
      declaredLanguage: rom?.language,
      romanizedByText: rom?.byText ?? const {},
      rubyByText: rubyByText,
    );
    if (reading == null) return _emptyReading;

    return (
      romanizedText: rom?.data,
      romanizedLanguage: reading.language.isEmpty ? null : reading.language,
      reading: reading,
    );
  } on Object catch (e) {
    _log.warning('Dropped plugin reading (${e.runtimeType})');
    return _emptyReading;
  }
}

_ParsedRomanized? _safeReadRomanized(Object? raw, OnlineText lyrics) {
  try {
    return _readRomanized(raw, lyrics);
  } on Object catch (e) {
    _log.warning(
      'Dropped malformed plugin romanized reading (${e.runtimeType})',
    );
    return null;
  }
}

Map<String, LineReading> _safeReadRuby(Object? raw, OnlineText lyrics) {
  try {
    return _readRuby(raw, lyrics);
  } on Object catch (e) {
    _log.warning('Dropped malformed plugin ruby reading (${e.runtimeType})');
    return const {};
  }
}

typedef _ParsedRomanized = ({
  String data,
  String? language,
  Map<String, String> byText,
});

_ParsedRomanized? _readRomanized(Object? raw, OnlineText lyrics) {
  if (raw == null || raw is! Map) return null;
  // Measure the raw JSON size of the entire romanized block (including
  // `language` and any unknown fields) before cleaning or trimming.
  if (_exceedsRawJsonBudget(raw, maxRomanizedBytes)) return null;

  final rawData = raw['data'];
  if (rawData is! String) return null;
  if (hasUnpairedSurrogate(rawData)) return null;

  final rawLang = raw['language'];
  String? language;
  if (rawLang != null) {
    if (rawLang is! String || hasUnpairedSurrogate(rawLang)) return null;
    final cleaned = rawLang.replaceAll(unsafeControlAndBidiChars, '').trim();
    if (cleaned.isNotEmpty) {
      if (cleaned.length > 35 || !_bcp47Tag.hasMatch(cleaned)) return null;
      language = cleaned;
    }
  }

  final cleanedData = cleanPluginRomanizedText(rawData);
  if (cleanedData == null) return null;

  final aligned = alignRomanizedLines(
    lyrics: lyrics,
    romanizedData: cleanedData,
  );
  if (aligned.isEmpty) return null;
  return (data: cleanedData, language: language, byText: aligned);
}

Map<String, LineReading> _readRuby(Object? raw, OnlineText lyrics) {
  if (raw == null || raw is! List || raw.isEmpty) return const {};
  // Check T9 shape and enforce depth/byte budget without calling jsonEncode on
  // arbitrary untrusted trees (which can throw on non-finite numbers or deep
  // nesting).
  if (!_hasValidRubyShape(raw)) return const {};
  if (_exceedsRawJsonBudget(raw, maxRubyBytes)) return const {};

  final lyricLines = <String>{
    for (final line in lyrics.lines)
      if (line.text.trim().isNotEmpty) line.text.trim(),
  };
  if (lyricLines.isEmpty) return const {};

  final result = <String, LineReading>{};
  for (final item in raw) {
    final map = item as Map;
    final rawText = map['text'] as String;
    // Filtering a key could redirect spans to a different lyric line.
    if (unsafeControlAndBidiChars.hasMatch(rawText)) continue;
    final rawSegments = map['segments'] as List;

    if (rawSegments.any(
      (seg) =>
          unsafeControlAndBidiChars.hasMatch((seg as Map)['text'] as String),
    )) {
      continue;
    }

    final joined = joinRubySegments([
      for (final seg in rawSegments)
        (text: (seg as Map)['text'] as String, ruby: seg['ruby'] as String?),
    ]);
    if (joined == null) return const {};
    final spans = joined.spans;

    final full = joined.text;
    final trimmed = full.trim();
    final declared = rawText.trim();
    if (declared != trimmed) return const {};
    if (trimmed.isEmpty || spans.isEmpty) continue;
    if (!lyricLines.contains(trimmed)) continue;

    final lead = full == trimmed ? 0 : full.indexOf(trimmed);
    final rebased = lead == 0
        ? spans
        : [
            for (final s in spans)
              RubySpan(start: s.start - lead, end: s.end - lead, text: s.text),
          ];
    final lineReading = LineReading.sanitized(
      sourceText: trimmed,
      ruby: rebased,
    );
    if (lineReading.hasRuby) {
      result.putIfAbsent(trimmed, () => lineReading);
    }
  }
  return result;
}

/// [segments] joined into one line, with a span for each ruby that is not
/// blank once cleaned; null when a ruby sits on an empty text.
({String text, List<RubySpan> spans})? joinRubySegments(
  Iterable<({String text, String? ruby})> segments,
) {
  final joined = StringBuffer();
  final spans = <RubySpan>[];
  var offset = 0;
  for (final segment in segments) {
    final ruby = segment.ruby?.replaceAll(unsafeControlAndBidiChars, '').trim();
    if (ruby != null && ruby.isNotEmpty) {
      if (segment.text.isEmpty) return null;
      spans.add(
        RubySpan(start: offset, end: offset + segment.text.length, text: ruby),
      );
    }
    joined.write(segment.text);
    offset += segment.text.length;
  }
  return (text: joined.toString(), spans: spans);
}

bool _hasValidRubyShape(List<Object?> raw) {
  for (final item in raw) {
    if (item is! Map) return false;
    final rawText = item['text'];
    if (rawText is! String || hasUnpairedSurrogate(rawText)) return false;
    final rawSegments = item['segments'];
    if (rawSegments is! List || rawSegments.isEmpty) return false;
    for (final seg in rawSegments) {
      if (seg is! Map) return false;
      final segText = seg['text'];
      if (segText is! String || hasUnpairedSurrogate(segText)) return false;
      final segRuby = seg['ruby'];
      if (segRuby != null &&
          (segRuby is! String || hasUnpairedSurrogate(segRuby))) {
        return false;
      }
    }
  }
  return true;
}

/// Returns true when [root] exceeds [maxBytes] in serialized JSON UTF-8 bytes,
/// nests deeper than [_maxReadingJsonDepth], or contains a non-finite number or
/// unsupported JSON value, including unpaired surrogates in keys or values.
bool _exceedsRawJsonBudget(Object? root, int maxBytes) =>
    _measureRawJsonBytes(root, maxBytes, 1) < 0;

int _measureRawJsonBytes(Object? node, int remaining, int depth) {
  if (remaining < 0 || depth > _maxReadingJsonDepth) return -1;
  if (node == null) return remaining - 4;
  if (node is bool) return remaining - (node ? 4 : 5);
  if (node is num) {
    if (node is double && !node.isFinite) return -1;
    return remaining - node.toString().length;
  }
  if (node is String) return _consumeJsonStringBytes(node, remaining);
  if (node is List) {
    var left = remaining - 2;
    if (left < 0) return -1;
    if (node.isEmpty) return left;
    if (depth + 1 > _maxReadingJsonDepth) return -1;
    left -= node.length - 1;
    if (left < 0) return -1;
    for (var i = 0; i < node.length; i++) {
      left = _measureRawJsonBytes(node[i], left, depth + 1);
      if (left < 0) return -1;
    }
    return left;
  }
  if (node is Map) {
    var left = remaining - 2;
    if (left < 0) return -1;
    if (node.isEmpty) return left;
    if (depth + 1 > _maxReadingJsonDepth) return -1;
    left -= node.length - 1;
    if (left < 0) return -1;
    for (final entry in node.entries) {
      final k = entry.key;
      if (k is! String) return -1;
      left = _consumeJsonStringBytes(k, left);
      if (left < 0) return -1;
      left -= 1; // ':'
      if (left < 0) return -1;
      left = _measureRawJsonBytes(entry.value, left, depth + 1);
      if (left < 0) return -1;
    }
    return left;
  }
  return -1;
}

int _consumeJsonStringBytes(String s, int remaining) {
  var left = remaining - 2; // surrounding quotes
  if (left < 0) return -1;
  final len = s.length;
  if (len > left) return -1;
  for (var i = 0; i < len; i++) {
    final u = s.codeUnitAt(i);
    if (u < 0x80) {
      if (u == 0x22 || u == 0x5C) {
        left -= 2;
      } else if (u < 0x20) {
        left -= (u == 0x08 || u == 0x09 || u == 0x0A || u == 0x0C || u == 0x0D)
            ? 2
            : 6;
      } else {
        left -= 1;
      }
    } else if (u < 0x800) {
      left -= 2;
    } else if (u >= 0xD800 && u <= 0xDFFF) {
      if (u > 0xDBFF || i + 1 == len) return -1;
      final next = s.codeUnitAt(++i);
      if (next < 0xDC00 || next > 0xDFFF) return -1;
      left -= 4;
    } else {
      left -= 3;
    }
    if (left < 0) return -1;
  }
  return left;
}

String _resolveReadingLanguage(String? declaredLanguage, OnlineText lyrics) {
  final trimmed = declaredLanguage?.trim() ?? '';
  if (trimmed.isNotEmpty) return trimmed;
  final detected = detectSongReadingLang([
    for (final line in lyrics.lines) line.text,
  ]);
  return detected?.bcp47 ?? '';
}
