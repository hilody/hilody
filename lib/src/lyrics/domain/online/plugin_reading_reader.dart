import 'dart:convert';

import '../../../foundation/text/unsafe_text.dart';
import '../../../text/domain/line_reading.dart';
import '../../../text/domain/reading_script.dart';
import '../../../text/domain/ruby_span.dart';
import '../lrc_parser.dart';
import '../lyrics.dart';
import '../reading/lyrics_reading.dart';
import 'online_text.dart';
import 'plugin_output.dart';

// BCP 47 language tag (e.g. `ja`, `ja-Latn`, `zh-Latn-pinyin`, `ko-Latn`).
final _bcp47Tag = RegExp(r'^[A-Za-z]{2,3}(-[A-Za-z0-9]{1,8}){0,3}$');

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
/// - Synced lyrics: parses [romanizedData] as LRC and pairs lines by exact
///   timestamp (consuming repeated timestamps in order). Returns empty if
///   [romanizedData] has no timed lines or no timestamp matches.
/// - Plain lyrics: requires the exact same number of non-empty lines; any
///   mismatch drops the entire romanized part (returns empty).
Map<String, String> alignRomanizedLines({
  required OnlineText lyrics,
  required String romanizedData,
}) {
  if (lyrics.synced) {
    final romParsed = parseLyricsText(romanizedData, LyricsOrigin.lrc);
    if (romParsed == null || !romParsed.synced) return const {};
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

  final lyricLines = [
    for (final line in lyrics.lines)
      if (line.text.trim().isNotEmpty) line.text.trim(),
  ];
  final romLines = [
    for (final line in romanizedData.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  if (lyricLines.isEmpty || romLines.length != lyricLines.length) {
    return const {};
  }
  final aligned = <String, String>{};
  for (var i = 0; i < lyricLines.length; i++) {
    aligned.putIfAbsent(lyricLines[i], () => romLines[i]);
  }
  return aligned;
}

/// Builds a sanitized [LyricsReading] by combining aligned romanized lines and
/// decoded ruby lines for [lyrics]. Falls back to T7 script detection when
/// [declaredLanguage] is null or blank.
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
  final byText = <String, LineReading>{};
  for (final key in keys) {
    final trimmed = key.trim();
    if (trimmed.isEmpty) continue;
    final line = LineReading.sanitized(
      sourceText: trimmed,
      ruby: rubyByText[key]?.ruby ?? const [],
      text: romanizedByText[key],
    );
    if (!line.isEmpty) {
      byText.putIfAbsent(trimmed, () => line);
    }
  }
  if (byText.isEmpty) return null;
  final lang = _resolveReadingLanguage(declaredLanguage, lyrics);
  return LyricsReading(
    source: PluginReadingSource(installId: providerId, pluginName: pluginName),
    language: lang,
    byText: byText,
  );
}

/// Reads optional `romanized` and `ruby` fields from a plugin `lyrics` or
/// inline `search` object for already-parsed [lyrics].
///
/// Malformed or oversized reading parts are silently dropped while keeping the
/// lyrics (and any other valid reading part).
PluginReadingRead readPluginReading({
  required OnlineText lyrics,
  required String providerId,
  Object? rawRomanized,
  Object? rawRuby,
}) {
  final rom = _readRomanized(rawRomanized, lyrics);
  final rubyByText = _readRuby(rawRuby, lyrics);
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
}

typedef _ParsedRomanized = ({
  String data,
  String? language,
  Map<String, String> byText,
});

_ParsedRomanized? _readRomanized(Object? raw, OnlineText lyrics) {
  if (raw == null || raw is! Map) return null;
  final rawData = raw['data'];
  if (rawData is! String) return null;
  if (romanizedTextTooLarge(rawData)) return null;

  final rawLang = raw['language'];
  String? language;
  if (rawLang != null) {
    if (rawLang is! String) return null;
    final cleaned = rawLang.replaceAll(unsafeControlAndBidiChars, '').trim();
    if (cleaned.isNotEmpty) {
      if (cleaned.length > 35 || !_bcp47Tag.hasMatch(cleaned)) return null;
      language = cleaned;
    }
  }

  final cleanedData = stripUnsafeMultilineText(rawData);
  if (cleanedData.trim().isEmpty) return null;

  final aligned = alignRomanizedLines(
    lyrics: lyrics,
    romanizedData: cleanedData,
  );
  if (aligned.isEmpty) return null;
  return (data: cleanedData, language: language, byText: aligned);
}

Map<String, LineReading> _readRuby(Object? raw, OnlineText lyrics) {
  if (raw == null || raw is! List || raw.isEmpty) return const {};
  if (rubyPayloadTooLarge(jsonEncode(raw))) return const {};

  final lyricLines = <String>{
    for (final line in lyrics.lines)
      if (line.text.trim().isNotEmpty) line.text.trim(),
  };
  if (lyricLines.isEmpty) return const {};

  final result = <String, LineReading>{};
  for (final item in raw) {
    if (item is! Map) return const {};
    final rawText = item['text'];
    if (rawText != null && rawText is! String) return const {};
    final rawSegments = item['segments'];
    if (rawSegments is! List || rawSegments.isEmpty) return const {};

    final joined = StringBuffer();
    final spans = <RubySpan>[];
    var offset = 0;
    for (final seg in rawSegments) {
      if (seg is! Map) return const {};
      final segTextRaw = seg['text'];
      if (segTextRaw is! String) return const {};
      final segRubyRaw = seg['ruby'];
      if (segRubyRaw != null && segRubyRaw is! String) return const {};

      final segText = segTextRaw.replaceAll(unsafeControlAndBidiChars, '');
      final segRuby = segRubyRaw is String
          ? segRubyRaw.replaceAll(unsafeControlAndBidiChars, '').trim()
          : null;
      if (segRuby != null && segRuby.isNotEmpty) {
        if (segText.isEmpty) return const {};
        spans.add(
          RubySpan(start: offset, end: offset + segText.length, text: segRuby),
        );
      }
      joined.write(segText);
      offset += segText.length;
    }

    final full = joined.toString();
    final trimmed = full.trim();
    if (rawText is String) {
      final declared = rawText.replaceAll(unsafeControlAndBidiChars, '').trim();
      if (declared != trimmed) return const {};
    }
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

String _resolveReadingLanguage(String? declaredLanguage, OnlineText lyrics) {
  final trimmed = declaredLanguage?.trim() ?? '';
  if (trimmed.isNotEmpty) return trimmed;
  final detected = detectSongReadingLang([
    for (final line in lyrics.lines) line.text,
  ]);
  return detected?.bcp47 ?? '';
}
