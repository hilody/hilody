import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../database/state/database_providers.dart';
import '../../../foundation/domain/stored_data.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../text/domain/dict_status.dart';
import '../../../text/domain/inline_readings.dart';
import '../../../text/domain/line_reading.dart';
import '../../../text/domain/reading_script.dart';
import '../../../text/domain/romanizer.dart';
import '../../../text/state/text_providers.dart';
import '../../data/reading/cached_romanizer.dart';
import '../../data/reading/reading_cache.dart';
import '../../data/reading/ruby_json_codec.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_status.dart';
import '../../domain/reading/lyrics_reading.dart';
import '../../domain/reading/reading_prefs.dart';
import '../../domain/reading/ruby_coverage.dart';
import '../../domain/translation/translation_status.dart';
import '../playing_lyrics_providers.dart';
import 'ai_reading_providers.dart';
import 'reading_prefs_provider.dart';
import 'reading_script_provider.dart';
import 'reading_settings.dart';

export 'reading_script_provider.dart'
    show
        LyricsReadingKey,
        lyricsDetectedLangProvider,
        lyricsEngineLangProvider,
        lyricsReadingLangProvider;

final _log = Logger('hilody.lyrics.reading');

/// Resolved phonetic readings for [key.lyrics] (applying per-track preferences
/// when [key.trackId] is provided), filtered by the effective [ReadingPrefs].
/// A plugin's reading wins part by part over the on-device one (T6).
///
/// Emits `AsyncData(null)` when transliteration is disabled, no transliterable
/// script is detected, or no line has a reading under the active style.
final lyricsReadingProvider = Provider.autoDispose
    .family<AsyncValue<LyricsReading?>, LyricsReadingKey>((ref, key) {
      final uniqueLines = uniqueTrimmedLines(key.lyrics);
      if (uniqueLines.isEmpty) return const AsyncData<LyricsReading?>(null);

      final script = ref.watch(readingScriptProvider(key));
      if (script == null) return const AsyncLoading<LyricsReading?>();
      final (:tag, :detected) = script;
      final songLang = ref.watch(lyricsReadingLangProvider(key));
      if (songLang == null) return const AsyncData<LyricsReading?>(null);

      final prefsAsync = key.trackId == null
          ? AsyncData<ReadingPrefs>(ref.watch(globalReadingPrefsProvider))
          : ref.watch(readingPrefsProvider((key.trackId!, songLang.bcp47)));

      return prefsAsync.when(
        loading: () => const AsyncLoading<LyricsReading?>(),
        error: AsyncError<LyricsReading?>.new,
        data: (prefs) {
          if (!prefs.enabled) return const AsyncData<LyricsReading?>(null);
          if (isUnreadScript(script)) {
            // The plugin's reading as it was sent, or nothing.
            return AsyncData(
              prefs.isActiveFor(songLang) &&
                      prefs.source != ReadingSourceMode.onDeviceOnly
                  ? mergeLyricsReadings(plugin: key.lyrics.online?.reading)
                  : null,
            );
          }
          final activeLanguages = detected.lineLanguages.values.toSet();
          if (!activeLanguages.any(prefs.isActiveFor)) {
            return const AsyncData<LyricsReading?>(null);
          }
          final rawAsync = ref.watch(
            _rawLyricsReadingProvider((
              words: jsonEncode(uniqueLines),
              tag: tag,
            )),
          );
          // Watched only at the AI source: the other two never read it.
          final ai = prefs.source == ReadingSourceMode.aiPlugin
              ? _watchAiReading(ref, key, uniqueLines, detected)
              : null;
          LyricsReading? shown(LyricsReading? raw) => _applyReadingPrefs(
            _withPluginReading(raw, key.lyrics, prefs, ai),
            prefs,
            detected,
          );
          // While it reads again, what it read before stays on screen.
          return rawAsync.hasValue
              ? AsyncData(shown(rawAsync.value))
              : rawAsync.whenData(shown);
        },
      );
    });

/// Phonetic readings for the currently playing song's shown lyrics.
final playingLyricsReadingProvider =
    Provider.autoDispose<AsyncValue<LyricsReading?>>((ref) {
      final playing = ref.watch(playingLyricsProvider);
      final shown = playing.lyrics;
      if (shown is! LyricsShown) return const AsyncData<LyricsReading?>(null);
      return ref.watch(
        lyricsReadingProvider((trackId: playing.trackId, lyrics: shown.lyrics)),
      );
    });

/// Language whose one-time dictionary download prompt should be shown for
/// [key.lyrics], or `null` when no prompt should appear.
final lyricsDictPromptProvider = Provider.autoDispose
    .family<ReadingLang?, LyricsReadingKey>((ref, key) {
      if (!ref.watch(dictionariesPublishedProvider)) return null;

      final uniqueLines = uniqueTrimmedLines(key.lyrics);
      if (uniqueLines.isEmpty) return null;

      final script = ref.watch(readingScriptProvider(key));
      if (script == null) return null;
      final (:tag, :detected) = script;
      final lang = detected.songLanguage;
      if (lang == null || !lang.needsDictionary) return null;
      if (!anyContainsHan(uniqueLines)) return null;

      final prefs = key.trackId == null
          ? ref.watch(globalReadingPrefsProvider)
          : ref
                .watch(readingPrefsProvider((key.trackId!, lang.bcp47)))
                .asData
                ?.value;
      if (prefs == null || !prefs.isActiveFor(lang)) return null;

      final dismissed = switch (lang) {
        ReadingLang.ja => ref.watch(readingJaDictPromptDismissedProvider),
        ReadingLang.zh => ref.watch(readingZhDictPromptDismissedProvider),
        ReadingLang.ko => true,
      };
      if (dismissed) return null;

      // The reminder stays through a download and comes back after a failed
      // one. A dictionary that does not load is repaired in Settings.
      final wanted = ref.watch(
        dictStatusProvider(lang).select(
          (s) => switch (s.asData?.value) {
            DictNotDownloaded() || DictDownloading() => true,
            DictError(:final kind) => kind != DictErrorKind.loadFailed,
            _ => false,
          },
        ),
      );
      if (!wanted) return null;

      final rawAsync = ref.watch(
        _rawLyricsReadingProvider((words: jsonEncode(uniqueLines), tag: tag)),
      );
      if (rawAsync.isLoading) return null;
      final raw = rawAsync.asData?.value;
      LyricsReading? ai;
      if (prefs.source == ReadingSourceMode.aiPlugin) {
        final id = key.trackId;
        // A running read may cover the Han: no notice that comes and goes.
        if (id != null &&
            ref.watch(
              trackAiReadingProvider(id)
                  .select((v) => v.status is StatusLoading),
            )) {
          return null;
        }
        ai = _watchAiReading(ref, key, uniqueLines, detected);
      }
      final merged = _withPluginReading(raw, key.lyrics, prefs, ai);
      return _hasUncoveredHan(uniqueLines, merged, prefs, detected, lang)
          ? lang
          : null;
    });

/// Refresh open lyrics only after the cache transaction has committed.
final readingCacheProvider = Provider<StoredData>(
  (ref) => ReadingCache(
    ref.watch(appDatabaseProvider),
    onCleared: () {
      if (ref.mounted) ref.invalidate(_rawLyricsReadingProvider);
    },
  ),
);

/// The engine behind the stored readings. Without a database or the native
/// library the engine is used as it is.
final _storedRomanizerProvider =
    Provider.autoDispose<({Romanizer romanizer, String engineVersion})>((ref) {
      final engine = ref.watch(romanizerProvider);
      try {
        final version = ref.watch(textEngineVersionProvider);
        return (
          romanizer: CachedRomanizer(
            engine: engine,
            db: ref.watch(appDatabaseProvider),
            engineVersion: version,
            dictVersion: (lang) => ref.read(dictEngineProvider).versionOf(lang),
            now: () => DateTime.now().millisecondsSinceEpoch,
          ),
          engineVersion: version,
        );
      } on Object catch (e) {
        _log.warning('readings are not stored: ${e.runtimeType}');
        return (romanizer: engine, engineVersion: 'unknown');
      }
    });

/// Keyed by the words (JSON: a line may hold a newline) and the language tag:
/// lyrics loaded again with the same text keep their reading.
final _rawLyricsReadingProvider = FutureProvider.autoDispose
    .family<LyricsReading?, ({String words, String? tag})>((ref, key) async {
      final uniqueLines = (jsonDecode(key.words) as List).cast<String>();

      final detected = detectReadingScript(uniqueLines, trackLanguage: key.tag);
      final songLang = detected.songLanguage;
      if (songLang == null) return null;

      final (:romanizer, :engineVersion) = ref.watch(_storedRomanizerProvider);
      // A dictionary installed or removed changes what the engine reads.
      for (final lang in detected.lineLanguages.values.toSet()) {
        if (lang.needsDictionary) ref.watch(installedDictProvider(lang));
      }
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);

      final inlineByLine = <String, InlineReadingsResult>{};
      final byLang = <ReadingLang, List<(String original, String query)>>{};

      for (final line in uniqueLines) {
        final inline = inlineReadings(line);
        inlineByLine[line] = inline;
        final lang = detected.languageFor(line);
        if (lang != null) {
          final query = inline.hasInlineReadings ? inline.shown : line;
          (byLang[lang] ??= []).add((line, query));
        }
      }

      final engineByLine = <String, LineReading>{};
      var usedEngine = false;
      String? dictVersion;

      for (final entry in byLang.entries) {
        if (cancel.isCancelled) return null;
        final queries = {for (final (_, query) in entry.value) query}
            .toList(growable: false);
        final ReadingBatch batch;
        try {
          batch = await romanizer.read(queries, entry.key, cancel: cancel);
        } on Object catch (e) {
          // The lyrics still show. Type only: a message can quote a line.
          _log.warning(
            'reading failed (${entry.key.name}, ${queries.length} lines): '
            '${e.runtimeType}',
          );
          continue;
        }
        if (cancel.isCancelled) return null;
        if (batch.usedDictionary) {
          dictVersion = ref.read(installedDictProvider(entry.key));
        }
        final noDictionary = entry.key.needsDictionary && !batch.usedDictionary;
        for (final (original, query) in entry.value) {
          // Without its dictionary the engine copies Han through: half a
          // reading is shown as none.
          if (noDictionary && containsHan(query)) continue;
          final found = batch.lines[query] ?? batch.lines[original];
          if (found != null && !found.isEmpty) {
            engineByLine[original] = found;
            usedEngine = true;
          }
        }
      }

      final byText = <String, LineReading>{};
      for (final line in uniqueLines) {
        final inline = inlineByLine[line]!;
        final merged = _withInline(line, inline, engineByLine[line]);
        if (merged != null && !merged.isEmpty) {
          byText[line] = merged;
        }
      }

      if (byText.isEmpty) return null;
      return LyricsReading(
        // Inline-only readings (T10) carry no external credit.
        source: usedEngine
            ? EngineReadingSource(
                engineVersion: engineVersion,
                dictVersion: dictVersion,
              )
            : const InlineReadingSource(),
        language: songLang.bcp47,
        byText: byText,
      );
    });

/// [read], made of [line] without its bracketed readings, with those put back:
/// they win (T10).
LineReading? _withInline(
  String line,
  InlineReadingsResult inline,
  LineReading? read,
) {
  final inlineReading = inline.hasInlineReadings
      ? LineReading.sanitized(
          sourceText: line,
          displayText: inline.shown,
          ruby: inline.ruby,
        )
      : null;
  final readForMerge =
      read != null && inline.hasInlineReadings && read.displayText == null
      ? LineReading(
          displayText: read.hasRuby ? inline.shown : null,
          ruby: read.ruby,
          text: read.text,
          segments: read.segments,
        )
      : read;
  return mergeLineReading(
    sourceText: line,
    plugin: inlineReading,
    engine: readForMerge,
  );
}

/// What the AI plugin of this song read, as far as it is there; null without a
/// track.
LyricsReading? _watchAiReading(
  Ref ref,
  LyricsReadingKey key,
  List<String> lines,
  DetectedReadingScript detected,
) {
  final id = key.trackId;
  final lang = detected.songLanguage;
  if (id == null || lang == null) return null;
  final (map, installId) = ref.watch(
    trackAiReadingProvider(id).select((v) => (v.map, v.installId)),
  );
  if (installId == null || map.isEmpty) return null;
  final byText = <String, LineReading>{};
  for (final line in lines) {
    if (detected.languageFor(line) != lang) continue;
    final text = aiReadingText(line);
    final read = decodeLineReading(text, map[text] ?? '');
    if (read == null) continue;
    final merged = _withInline(line, inlineReadings(line), read);
    if (merged != null) byText[line] = merged;
  }
  if (byText.isEmpty) return null;
  final name = ref
      .watch(readingPluginsProvider)
      .asData
      ?.value
      .where((p) => p.installId == installId)
      .firstOrNull
      ?.name;
  return LyricsReading(
    source: PluginReadingSource(installId: installId, pluginName: name),
    language: lang.bcp47,
    byText: byText,
  );
}

/// [onDevice] under the reading the chosen source adds to it.
LyricsReading? _withPluginReading(
  LyricsReading? onDevice,
  Lyrics lyrics,
  ReadingPrefs prefs,
  LyricsReading? ai,
) => switch (prefs.source) {
  ReadingSourceMode.onDeviceOnly => onDevice,
  ReadingSourceMode.auto => mergeLyricsReadings(
    plugin: lyrics.online?.reading,
    engine: onDevice,
  ),
  // What came with the lyrics is not used here.
  ReadingSourceMode.aiPlugin => mergeLyricsReadings(
    plugin: ai,
    engine: onDevice,
  ),
};

LyricsReading? _applyReadingPrefs(
  LyricsReading? raw,
  ReadingPrefs prefs,
  DetectedReadingScript detected,
) {
  if (raw == null || !prefs.enabled) return null;

  final filtered = <String, LineReading>{};
  for (final entry in raw.byText.entries) {
    final lineLang = detected.languageFor(entry.key) ?? detected.songLanguage;
    if (lineLang == null) continue;
    final keepRuby = prefs.showsRuby(lineLang);
    final keepText = prefs.showsText(lineLang);
    if (!keepRuby && !keepText) continue;

    final lr = entry.value;
    final out = LineReading.sanitized(
      sourceText: entry.key,
      displayText: keepRuby ? lr.displayText : null,
      ruby: keepRuby ? lr.ruby : const [],
      text: keepText ? lr.text : null,
      // Segments of a stripped text do not fit the brackets shown without it.
      segments: keepText && (keepRuby || lr.displayText == null)
          ? lr.segments
          : const [],
    );
    if (!out.isEmpty) {
      filtered[entry.key] = out;
    }
  }

  if (filtered.isEmpty) return null;
  return LyricsReading(
    source: raw.source,
    language: raw.language,
    byText: filtered,
  );
}

bool _hasUncoveredHan(
  Iterable<String> lines,
  LyricsReading? raw,
  ReadingPrefs prefs,
  DetectedReadingScript detected,
  ReadingLang fallbackLang,
) {
  for (final line in lines) {
    final lr = raw?.readingForText(line);
    final shown = lr?.shownText(line) ?? line;
    if (!containsHan(shown)) continue;
    if (lr != null) {
      if (allHanCoveredByRuby(shown, lr.ruby)) continue;
      final lineLang = detected.languageFor(line) ?? fallbackLang;
      if (!prefs.showsRuby(lineLang) && lr.hasText) continue;
    }
    return true;
  }
  return false;
}
