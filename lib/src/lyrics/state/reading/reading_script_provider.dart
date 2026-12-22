import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';
import '../../../text/domain/reading_script.dart';
import '../../../text/domain/romanizer.dart';
import '../../domain/lyrics.dart';
import '../../domain/reading/lyrics_reading.dart';
import '../../domain/reading/ruby_coverage.dart';
import '../lyrics_facts_provider.dart';

/// Identifies the lyrics and optional track whose transliteration is requested.
typedef LyricsReadingKey = ({TrackId? trackId, Lyrics lyrics});

/// The language tag that decides for [lyrics]: the track's when it is one that
/// says how to read, else the language the lyrics' plugin declares.
String? effectiveReadingTag(String? trackTag, Lyrics lyrics) =>
    switch (trackTag?.trim().toLowerCase()) {
      final t && ('jpn' || 'zho' || 'kor' || 'yue') => t,
      'cmn' => 'zho',
      // Any other tag says nothing here: the plugin's language does.
      _ => switch (primaryLanguage(lyrics.online?.reading?.language ?? '')) {
        'ja' => 'jpn',
        'zh' || 'cmn' => 'zho',
        'ko' => 'kor',
        'yue' => 'yue',
        _ => null,
      },
    };

/// The reading languages of [key], from its words, the track's language tag and
/// the language its plugin declares (T7); `null` while the tag is read. [tag] is
/// the language that decided, and what the engine is told: `yue` is not read on
/// the device.
final readingScriptProvider = Provider.autoDispose
    .family<({String? tag, DetectedReadingScript detected})?, LyricsReadingKey>(
      (ref, key) {
        final lines = uniqueTrimmedLines(key.lyrics);
        final id = key.trackId;
        // Only Han-only lines depend on the tag: nothing else waits for it.
        String? trackTag;
        if (id != null && anyContainsHan(lines)) {
          final facts = ref.watch(
            lyricsFactsProvider(id).select(
              (f) =>
                  (ready: f.hasValue || f.hasError, tag: f.value?.languageTag),
            ),
          );
          if (!facts.ready) return null;
          trackTag = facts.tag;
        }
        final tag = effectiveReadingTag(trackTag, key.lyrics);
        return (
          tag: tag,
          detected: detectReadingScript(lines, trackLanguage: tag),
        );
      },
    );

/// A Cantonese song in Han only: nothing is read on the device.
bool isUnreadScript(({String? tag, DetectedReadingScript detected}) script) =>
    script.tag == 'yue' && script.detected.songLanguage == null;

/// Language of the song for CJK font selection (lyric views set a matching
/// `Locale`, even when transliteration is off or pending), or `null` for lyrics
/// without one. Cantonese uses the Chinese fonts.
final lyricsDetectedLangProvider = Provider.autoDispose
    .family<ReadingLang?, LyricsReadingKey>((ref, key) {
      final script = ref.watch(readingScriptProvider(key));
      if (script == null) return null;
      return isUnreadScript(script)
          ? ReadingLang.zh
          : script.detected.songLanguage;
    });

/// Language the song's transliteration switches act on, or `null` when there is
/// nothing to switch: a Cantonese song has only what its plugin sent.
final lyricsReadingLangProvider = Provider.autoDispose
    .family<ReadingLang?, LyricsReadingKey>((ref, key) {
      final script = ref.watch(readingScriptProvider(key));
      if (script == null) return null;
      if (!isUnreadScript(script)) return script.detected.songLanguage;
      return key.lyrics.online?.reading == null ? null : ReadingLang.zh;
    });

/// Language the device reads the song in, or `null` when it reads nothing: a
/// Cantonese song shows its plugin's reading, which has no styles and needs no
/// dictionary.
final lyricsEngineLangProvider = Provider.autoDispose
    .family<ReadingLang?, LyricsReadingKey>(
      (ref, key) =>
          ref.watch(readingScriptProvider(key))?.detected.songLanguage,
    );

/// The distinct non-blank trimmed line texts, in first-seen order.
List<String> uniqueTrimmedLines(Lyrics lyrics) {
  final out = <String>[];
  final seen = <String>{};
  for (final line in lyrics.lines) {
    final trimmed = line.text.trim();
    if (trimmed.isEmpty || !seen.add(trimmed)) continue;
    out.add(trimmed);
  }
  return out;
}

bool anyContainsHan(Iterable<String> lines) {
  for (final line in lines) {
    if (containsHan(line)) return true;
  }
  return false;
}
