import 'package:collection/collection.dart';

import '../../../text/domain/line_reading.dart';
import '../../../text/domain/reading_segment.dart';
import '../../../text/domain/ruby_span.dart';
import '../lyrics.dart';

/// Provenance of a [LyricsReading] (T6).
sealed class ReadingSource {
  const ReadingSource();
}

/// Reading extracted purely from inline parenthetical annotations inside the
/// lyrics themselves (T10); carries no external credit.
final class InlineReadingSource extends ReadingSource {
  const InlineReadingSource();

  @override
  bool operator ==(Object other) => other is InlineReadingSource;

  @override
  int get hashCode => runtimeType.hashCode;

  @override
  String toString() => 'InlineReadingSource()';
}

/// Reading bundled with lyrics returned by a plugin (or produced by an AI
/// plugin in 12c).
final class PluginReadingSource extends ReadingSource {
  const PluginReadingSource({
    required this.installId,
    this.pluginName,
    this.pluginVersion,
  });

  final String installId;
  final String? pluginName;
  final String? pluginVersion;

  @override
  bool operator ==(Object other) =>
      other is PluginReadingSource &&
      other.installId == installId &&
      other.pluginName == pluginName &&
      other.pluginVersion == pluginVersion;

  @override
  int get hashCode =>
      Object.hash(PluginReadingSource, installId, pluginName, pluginVersion);

  @override
  String toString() =>
      'PluginReadingSource($installId, name: $pluginName, version: $pluginVersion)';
}

/// Reading generated locally by the on-device transliteration engine.
final class EngineReadingSource extends ReadingSource {
  const EngineReadingSource({required this.engineVersion, this.dictVersion});

  final String engineVersion;

  /// Dictionary version used; `null` when no dictionary was needed (e.g.
  /// Korean or kana-only Japanese).
  final String? dictVersion;

  @override
  bool operator ==(Object other) =>
      other is EngineReadingSource &&
      other.engineVersion == engineVersion &&
      other.dictVersion == dictVersion;

  @override
  int get hashCode =>
      Object.hash(EngineReadingSource, engineVersion, dictVersion);

  @override
  String toString() =>
      'EngineReadingSource($engineVersion, dict: $dictVersion)';
}

/// Part-by-part merge where a plugin provided one part (e.g. romanized line)
/// and the on-device engine filled in the missing part (e.g. ruby spans).
final class CombinedReadingSource extends ReadingSource {
  const CombinedReadingSource({required this.plugin, required this.engine});

  final PluginReadingSource plugin;
  final EngineReadingSource engine;

  @override
  bool operator ==(Object other) =>
      other is CombinedReadingSource &&
      other.plugin == plugin &&
      other.engine == engine;

  @override
  int get hashCode => Object.hash(CombinedReadingSource, plugin, engine);

  @override
  String toString() => 'CombinedReadingSource($plugin + $engine)';
}

/// Transliteration for a song's lyrics, aligned by trimmed line text
/// (`line.text.trim()`) rather than line index so intro gaps, outer
/// whitespace, and repeated choruses resolve consistently (T8).
class LyricsReading {
  factory LyricsReading({
    required ReadingSource source,
    required String language,
    required Map<String, LineReading> byText,
  }) => LyricsReading._(
    source: source,
    language: language,
    byText: _normalizeByText(byText),
  );

  const LyricsReading._({
    required this.source,
    required this.language,
    required this.byText,
  });

  final ReadingSource source;

  /// BCP 47 language tag (e.g. `ja`, `zh`, `ko`).
  final String language;

  /// Unmodifiable map from trimmed `line.text` to its sanitized [LineReading].
  final Map<String, LineReading> byText;

  /// Looks up the reading for [line] by trimmed text.
  ///
  /// Returns `null` for gap / blank lines. When [line] has leading or trailing
  /// whitespace, shifts ruby, segment, and display offsets by the number of
  /// leading UTF-16 code units removed by `trim()`.
  LineReading? readingFor(LyricLine line) => readingForText(line.text);

  /// Looks up the reading for [lineText] by trimmed key and shifts UTF-16
  /// offsets when [lineText] has outer whitespace.
  LineReading? readingForText(String lineText) {
    final trimmed = lineText.trim();
    if (trimmed.isEmpty) return null;

    final entry = byText[trimmed];
    if (entry == null) return null;

    final validTrimmed = entry.validatedFor(trimmed);
    if (validTrimmed.isEmpty) return null;

    if (trimmed == lineText) return validTrimmed;

    final lead = lineText.indexOf(trimmed);
    final shiftedDisplay = validTrimmed.displayText == null
        ? null
        : '${lineText.substring(0, lead)}'
              '${validTrimmed.displayText}'
              '${lineText.substring(lead + trimmed.length)}';
    final shiftedRuby = [
      for (final span in validTrimmed.ruby)
        RubySpan(
          start: span.start + lead,
          end: span.end + lead,
          text: span.text,
        ),
    ];
    final shiftedSegments = [
      for (final seg in validTrimmed.segments)
        ReadingSegment(
          srcStart: seg.srcStart + lead,
          srcEnd: seg.srcEnd + lead,
          readStart: seg.readStart,
          readEnd: seg.readEnd,
        ),
    ];
    final shifted = LineReading.sanitized(
      sourceText: lineText,
      displayText: shiftedDisplay,
      ruby: shiftedRuby,
      text: validTrimmed.text,
      segments: shiftedSegments,
    );
    return shifted.isEmpty ? null : shifted;
  }

  @override
  bool operator ==(Object other) =>
      other is LyricsReading &&
      other.source == source &&
      other.language == language &&
      const MapEquality<String, LineReading>().equals(other.byText, byText);

  @override
  int get hashCode => Object.hash(
    source,
    language,
    const MapEquality<String, LineReading>().hash(byText),
  );

  @override
  String toString() =>
      'LyricsReading($source, $language, ${byText.length} lines)';
}

/// Merges one line's reading from [plugin] and [engine] part by part (T6):
/// ruby and romanized line text are chosen independently, with [plugin] winning
/// each part it provides and [engine] filling in any missing part.
LineReading? mergeLineReading({
  required String sourceText,
  LineReading? plugin,
  LineReading? engine,
}) {
  final p = plugin?.validatedFor(sourceText);
  final e = engine?.validatedFor(sourceText);
  if (p == null && e == null) return null;

  final pHasRuby = p != null && p.hasRuby;
  final eHasRuby = e != null && e.hasRuby;
  final pHasText = p != null && p.hasText;
  final eHasText = e != null && e.hasText;

  if (!pHasRuby && !eHasRuby && !pHasText && !eHasText) return null;

  final List<RubySpan> ruby;
  final String? displayText;
  if (pHasRuby) {
    ruby = p.ruby;
    displayText = p.displayText;
  } else if (eHasRuby) {
    ruby = e.ruby;
    displayText = e.displayText;
  } else {
    ruby = const [];
    displayText = p?.displayText ?? e?.displayText;
  }

  final String? text;
  final List<ReadingSegment> segments;
  if (pHasText) {
    text = p.text;
    segments = p.displayText == displayText ? p.segments : const [];
  } else if (eHasText) {
    text = e.text;
    segments = e.displayText == displayText ? e.segments : const [];
  } else {
    text = null;
    segments = const [];
  }

  final merged = LineReading.sanitized(
    sourceText: sourceText,
    displayText: displayText,
    ruby: ruby,
    text: text,
    segments: segments,
  );
  return merged.isEmpty ? null : merged;
}

/// Merges [plugin] and [engine] song readings part by part (T6).
///
/// Every line in each source is validated via [LineReading.validatedFor] (even
/// when only one source is provided), and whitespace-only parts are treated as
/// absent. Returns `null` when no valid line remains.
///
/// Part-by-part merging happens only when both sources share the same primary
/// language subtag (`ja-Latn` is `ja`). When languages differ, the higher-priority source
/// ([plugin]) is returned as-is without mixing parts from [engine]. The
/// resulting [LyricsReading.language] always comes from the source actually
/// used.
LyricsReading? mergeLyricsReadings({
  LyricsReading? plugin,
  LyricsReading? engine,
}) {
  final validPlugin = _sanitizeReading(plugin);
  final validEngine = _sanitizeReading(engine);
  if (validPlugin == null) return validEngine;
  if (validEngine == null) return validPlugin;

  if (!_sameLanguage(validPlugin.language, validEngine.language)) {
    return validPlugin;
  }

  final keys = <String>{...validPlugin.byText.keys, ...validEngine.byText.keys};
  final merged = <String, LineReading>{};
  var usedPlugin = false;
  var usedEngine = false;

  for (final key in keys) {
    final p = validPlugin.byText[key];
    final e = validEngine.byText[key];

    final pRuby = p != null && p.hasRuby;
    final eRuby = e != null && e.hasRuby;
    final pText = p != null && p.hasText;
    final eText = e != null && e.hasText;

    if (pRuby) {
      usedPlugin = true;
    } else if (eRuby) {
      usedEngine = true;
    }
    if (pText) {
      usedPlugin = true;
    } else if (eText) {
      usedEngine = true;
    }

    final line = mergeLineReading(sourceText: key, plugin: p, engine: e);
    if (line != null) {
      merged[key] = line;
    }
  }

  if (merged.isEmpty) return null;

  final pluginSrc = _pluginSourceOf(validPlugin.source);
  final engineSrc = _engineSourceOf(validEngine.source);

  final ReadingSource source;
  final String language;
  if (usedPlugin && usedEngine && pluginSrc != null && engineSrc != null) {
    source = CombinedReadingSource(plugin: pluginSrc, engine: engineSrc);
    language = validPlugin.language;
  } else if (usedPlugin && !usedEngine) {
    source = validPlugin.source;
    language = validPlugin.language;
  } else if (usedEngine && !usedPlugin) {
    source = validEngine.source;
    language = validEngine.language;
  } else {
    source = validPlugin.source;
    language = validPlugin.language;
  }

  return LyricsReading._(
    source: source,
    language: language,
    byText: Map<String, LineReading>.unmodifiable(merged),
  );
}

LyricsReading? _sanitizeReading(LyricsReading? reading) {
  if (reading == null) return null;
  final cleaned = _normalizeByText(reading.byText);
  if (cleaned.isEmpty) return null;
  return LyricsReading._(
    source: reading.source,
    language: reading.language,
    byText: cleaned,
  );
}

Map<String, LineReading> _normalizeByText(Map<String, LineReading> raw) {
  final normalized = <String, LineReading>{};
  // Pass 1: exact trimmed keys take precedence over padded duplicates.
  for (final entry in raw.entries) {
    final trimmed = entry.key.trim();
    if (trimmed.isEmpty || entry.key != trimmed) continue;
    final valid = entry.value.validatedFor(trimmed);
    if (!valid.isEmpty) {
      normalized[trimmed] = valid;
    }
  }
  // Pass 2: padded keys are trimmed and rebased onto the trimmed text.
  for (final entry in raw.entries) {
    final trimmed = entry.key.trim();
    if (trimmed.isEmpty || entry.key == trimmed) continue;
    if (normalized.containsKey(trimmed)) continue;
    final rebased = _rebaseToTrimmed(entry.key, trimmed, entry.value);
    if (rebased != null) {
      normalized[trimmed] = rebased;
    }
  }
  return Map<String, LineReading>.unmodifiable(normalized);
}

LineReading? _rebaseToTrimmed(
  String rawKey,
  String trimmed,
  LineReading reading,
) {
  final validRaw = reading.validatedFor(rawKey);
  if (validRaw.isEmpty) return null;

  final lead = rawKey.indexOf(trimmed);
  final leadStr = rawKey.substring(0, lead);
  final trailStr = rawKey.substring(lead + trimmed.length);

  String? rebasedDisplay;
  var shift = lead;
  final rawDisplay = validRaw.displayText;
  if (rawDisplay != null) {
    if (rawDisplay.startsWith(leadStr) &&
        rawDisplay.endsWith(trailStr) &&
        rawDisplay.length >= leadStr.length + trailStr.length) {
      rebasedDisplay = rawDisplay.substring(
        leadStr.length,
        rawDisplay.length - trailStr.length,
      );
    } else {
      rebasedDisplay = rawDisplay;
      shift = 0;
    }
  }

  final rebasedRuby = [
    for (final span in validRaw.ruby)
      RubySpan(
        start: span.start - shift,
        end: span.end - shift,
        text: span.text,
      ),
  ];
  final rebasedSegments = [
    for (final seg in validRaw.segments)
      ReadingSegment(
        srcStart: seg.srcStart - shift,
        srcEnd: seg.srcEnd - shift,
        readStart: seg.readStart,
        readEnd: seg.readEnd,
      ),
  ];
  final rebased = LineReading.sanitized(
    sourceText: trimmed,
    displayText: rebasedDisplay,
    ruby: rebasedRuby,
    text: validRaw.text,
    segments: rebasedSegments,
  );
  return rebased.isEmpty ? null : rebased;
}

bool _sameLanguage(String a, String b) {
  final normA = _primaryLanguage(a);
  return normA.isNotEmpty && normA == _primaryLanguage(b);
}

/// Primary subtag, with the three-letter codes plugins may send shortened.
String _primaryLanguage(String tag) {
  final primary = tag.trim().toLowerCase().split(RegExp('[-_]')).first;
  return const {'jpn': 'ja', 'zho': 'zh', 'kor': 'ko'}[primary] ?? primary;
}

PluginReadingSource? _pluginSourceOf(ReadingSource source) => switch (source) {
  PluginReadingSource() => source,
  CombinedReadingSource(:final plugin) => plugin,
  EngineReadingSource() || InlineReadingSource() => null,
};

EngineReadingSource? _engineSourceOf(ReadingSource source) => switch (source) {
  EngineReadingSource() => source,
  CombinedReadingSource(:final engine) => engine,
  PluginReadingSource() || InlineReadingSource() => null,
};
