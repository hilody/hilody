import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../database/state/database_providers.dart';
import '../../../foundation/domain/stored_data.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../media/domain/track_id.dart';
import '../../../text/domain/dict_status.dart';
import '../../../text/domain/inline_readings.dart';
import '../../../text/domain/line_reading.dart';
import '../../../text/domain/reading_script.dart';
import '../../../text/domain/romanizer.dart';
import '../../../text/domain/ruby_span.dart';
import '../../../text/state/text_providers.dart';
import '../../data/reading/cached_romanizer.dart';
import '../../data/reading/reading_cache.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_status.dart';
import '../../domain/reading/lyrics_reading.dart';
import '../../domain/reading/reading_prefs.dart';
import '../lyrics_facts_provider.dart';
import '../playing_lyrics_providers.dart';
import 'reading_prefs_provider.dart';
import 'reading_settings.dart';

final _log = Logger('hilody.lyrics.reading');

/// Identifies the lyrics and optional track whose transliteration is requested.
typedef LyricsReadingKey = ({TrackId? trackId, Lyrics lyrics});

/// The reading languages of [key], from its words, the track's language tag and
/// the language its plugin declares (T7); `null` while the tag is read. [tag] is
/// the language that decided, and what the engine is told: `yue` is not read on
/// the device.
final _readingScriptProvider = Provider.autoDispose
    .family<({String? tag, DetectedReadingScript detected})?, LyricsReadingKey>(
      (ref, key) {
        final lines = _uniqueTrimmedLines(key.lyrics);
        final id = key.trackId;
        // Only Han-only lines depend on the tag: nothing else waits for it.
        String? trackTag;
        if (id != null && _containsHan(lines)) {
          final facts = ref.watch(
            lyricsFactsProvider(id).select(
              (f) =>
                  (ready: f.hasValue || f.hasError, tag: f.value?.languageTag),
            ),
          );
          if (!facts.ready) return null;
          trackTag = facts.tag?.trim().toLowerCase();
        }
        final tag = switch (trackTag) {
          'jpn' || 'zho' || 'kor' || 'yue' => trackTag,
          'cmn' => 'zho',
          // Any other tag says nothing here: the plugin's language does.
          _ => switch (primaryLanguage(
            key.lyrics.online?.reading?.language ?? '',
          )) {
            'ja' => 'jpn',
            'zh' || 'cmn' => 'zho',
            'ko' => 'kor',
            'yue' => 'yue',
            _ => null,
          },
        };
        return (
          tag: tag,
          detected: detectReadingScript(lines, trackLanguage: tag),
        );
      },
    );

/// A Cantonese song in Han only: nothing is read on the device.
bool _isUnread(({String? tag, DetectedReadingScript detected}) script) =>
    script.tag == 'yue' && script.detected.songLanguage == null;

/// Language of the song for CJK font selection (lyric views set a matching
/// `Locale`, even when transliteration is off or pending), or `null` for lyrics
/// without one. Cantonese uses the Chinese fonts.
final lyricsDetectedLangProvider = Provider.autoDispose
    .family<ReadingLang?, LyricsReadingKey>((ref, key) {
      final script = ref.watch(_readingScriptProvider(key));
      if (script == null) return null;
      return _isUnread(script) ? ReadingLang.zh : script.detected.songLanguage;
    });

/// Language the song's transliteration switches act on, or `null` when there is
/// nothing to switch: a Cantonese song has only what its plugin sent.
final lyricsReadingLangProvider = Provider.autoDispose
    .family<ReadingLang?, LyricsReadingKey>((ref, key) {
      final script = ref.watch(_readingScriptProvider(key));
      if (script == null) return null;
      if (!_isUnread(script)) return script.detected.songLanguage;
      return key.lyrics.online?.reading == null ? null : ReadingLang.zh;
    });

/// Language the device reads the song in, or `null` when it reads nothing: a
/// Cantonese song shows its plugin's reading, which has no styles and needs no
/// dictionary.
final lyricsEngineLangProvider = Provider.autoDispose
    .family<ReadingLang?, LyricsReadingKey>(
      (ref, key) =>
          ref.watch(_readingScriptProvider(key))?.detected.songLanguage,
    );

/// Resolved phonetic readings for [key.lyrics] (applying per-track preferences
/// when [key.trackId] is provided), filtered by the effective [ReadingPrefs].
/// A plugin's reading wins part by part over the on-device one (T6).
///
/// Emits `AsyncData(null)` when transliteration is disabled, no transliterable
/// script is detected, or no line has a reading under the active style.
final lyricsReadingProvider = Provider.autoDispose
    .family<AsyncValue<LyricsReading?>, LyricsReadingKey>((ref, key) {
      final uniqueLines = _uniqueTrimmedLines(key.lyrics);
      if (uniqueLines.isEmpty) return const AsyncData<LyricsReading?>(null);

      final script = ref.watch(_readingScriptProvider(key));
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
          if (_isUnread(script)) {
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
          LyricsReading? shown(LyricsReading? raw) => _applyReadingPrefs(
            _withPluginReading(raw, key.lyrics, prefs),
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

      final uniqueLines = _uniqueTrimmedLines(key.lyrics);
      if (uniqueLines.isEmpty) return null;

      final script = ref.watch(_readingScriptProvider(key));
      if (script == null) return null;
      final (:tag, :detected) = script;
      final lang = detected.songLanguage;
      if (lang == null || !lang.needsDictionary) return null;
      if (!_containsHan(uniqueLines)) return null;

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
      final merged = _withPluginReading(raw, key.lyrics, prefs);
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
          if (noDictionary && _containsHanInLine(query)) continue;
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
        final inlineReading = inline.hasInlineReadings
            ? LineReading.sanitized(
                sourceText: line,
                displayText: inline.shown,
                ruby: inline.ruby,
              )
            : null;
        final rawEngine = engineByLine[line];
        final engineForMerge =
            rawEngine != null &&
                inline.hasInlineReadings &&
                rawEngine.displayText == null
            ? LineReading(
                displayText: rawEngine.hasRuby ? inline.shown : null,
                ruby: rawEngine.ruby,
                text: rawEngine.text,
                segments: rawEngine.segments,
              )
            : rawEngine;
        final merged = mergeLineReading(
          sourceText: line,
          plugin: inlineReading,
          engine: engineForMerge,
        );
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

/// [onDevice] with what the lyrics' plugin sent, unless the user asked for
/// on-device readings only.
LyricsReading? _withPluginReading(
  LyricsReading? onDevice,
  Lyrics lyrics,
  ReadingPrefs prefs,
) => prefs.source == ReadingSourceMode.onDeviceOnly
    ? onDevice
    : mergeLyricsReadings(plugin: lyrics.online?.reading, engine: onDevice);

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
      segments: keepText ? lr.segments : const [],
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

List<String> _uniqueTrimmedLines(Lyrics lyrics) {
  final out = <String>[];
  final seen = <String>{};
  for (final line in lyrics.lines) {
    final trimmed = line.text.trim();
    if (trimmed.isEmpty || !seen.add(trimmed)) continue;
    out.add(trimmed);
  }
  return out;
}

bool _containsHan(Iterable<String> lines) {
  for (final line in lines) {
    if (_containsHanInLine(line)) return true;
  }
  return false;
}

bool _containsHanInLine(String line) {
  for (final rune in line.runes) {
    if (isHanCodePoint(rune)) return true;
  }
  return false;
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
    if (!_containsHanInLine(shown)) continue;
    if (lr != null) {
      if (_allHanCoveredByRuby(shown, lr.ruby)) continue;
      final lineLang = detected.languageFor(line) ?? fallbackLang;
      if (!prefs.showsRuby(lineLang) && lr.hasText) continue;
    }
    return true;
  }
  return false;
}

bool _allHanCoveredByRuby(String shown, List<RubySpan> ruby) {
  if (ruby.isEmpty) return !_containsHanInLine(shown);
  var offset = 0;
  for (final rune in shown.runes) {
    final len = rune > 0xFFFF ? 2 : 1;
    if (isHanCodePoint(rune)) {
      final covered = ruby.any(
        (span) => span.start <= offset && offset + len <= span.end,
      );
      if (!covered) return false;
    }
    offset += len;
  }
  return true;
}
