import 'package:collection/collection.dart';

import '../../../text/domain/line_reading.dart';
import '../../../text/domain/reading_segment.dart';
import '../../../text/domain/ruby_span.dart';
import '../lyrics.dart';

/// Provenance of a [LyricsReading] (T6).
sealed class ReadingSource {
  const ReadingSource();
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

/// Transliteration for a song's lyrics, aligned by exact line text (`line.text`)
/// rather than line index so intro gaps and repeated choruses resolve safely
/// (T8).
class LyricsReading {
  const LyricsReading({
    required this.source,
    required this.language,
    required this.byText,
  });

  final ReadingSource source;

  /// BCP 47 language tag (e.g. `ja`, `zh`, `ko`).
  final String language;

  /// Map from verbatim `line.text` to its [LineReading].
  final Map<String, LineReading> byText;

  /// Looks up the reading for [line] by text.
  ///
  /// Returns `null` for gap / blank lines. Checks exact `line.text` first; if
  /// absent and [line] has leading or trailing whitespace, falls back to the
  /// trimmed text and shifts ruby/segment offsets so indices stay aligned with
  /// [line.text].
  LineReading? readingFor(LyricLine line) => readingForText(line.text);

  /// Looks up the reading for [lineText] by exact key, falling back to trimmed
  /// text with shifted UTF-16 offsets when [lineText] has outer whitespace.
  LineReading? readingForText(String lineText) {
    final trimmed = lineText.trim();
    if (trimmed.isEmpty) return null;

    final exact = byText[lineText];
    if (exact != null) {
      final valid = exact.validatedFor(lineText);
      return valid.isEmpty ? null : valid;
    }

    if (trimmed == lineText) return null;
    final fromTrimmed = byText[trimmed];
    if (fromTrimmed == null) return null;

    final validTrimmed = fromTrimmed.validatedFor(trimmed);
    if (validTrimmed.isEmpty) return null;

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
/// Part-by-part merging happens only when both sources share the same
/// [LyricsReading.language]. When languages differ, the higher-priority source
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

  return LyricsReading(
    source: source,
    language: language,
    byText: Map<String, LineReading>.unmodifiable(merged),
  );
}

LyricsReading? _sanitizeReading(LyricsReading? reading) {
  if (reading == null) return null;
  final cleaned = <String, LineReading>{};
  for (final entry in reading.byText.entries) {
    if (entry.key.trim().isEmpty) continue;
    final valid = entry.value.validatedFor(entry.key);
    if (!valid.isEmpty) {
      cleaned[entry.key] = valid;
    }
  }
  if (cleaned.isEmpty) return null;
  return LyricsReading(
    source: reading.source,
    language: reading.language,
    byText: Map<String, LineReading>.unmodifiable(cleaned),
  );
}

bool _sameLanguage(String a, String b) {
  final normA = a.trim().toLowerCase();
  final normB = b.trim().toLowerCase();
  return normA.isNotEmpty && normA == normB;
}

PluginReadingSource? _pluginSourceOf(ReadingSource source) => switch (source) {
  PluginReadingSource() => source,
  CombinedReadingSource(:final plugin) => plugin,
  EngineReadingSource() => null,
};

EngineReadingSource? _engineSourceOf(ReadingSource source) => switch (source) {
  EngineReadingSource() => source,
  CombinedReadingSource(:final engine) => engine,
  PluginReadingSource() => null,
};
