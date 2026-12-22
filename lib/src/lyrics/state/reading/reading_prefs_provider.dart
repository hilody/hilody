import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../../media/domain/track_id.dart';
import '../../../text/domain/romanizer.dart';
import '../../data/reading/reading_prefs_store.dart';
import '../../domain/reading/reading_prefs.dart';
import 'reading_settings.dart';

/// Store for per-track transliteration overrides (`track_reading_prefs`).
final readingPrefsStoreProvider = Provider<ReadingPrefsStore>(
  (ref) => ReadingPrefsStore(ref.watch(appDatabaseProvider)),
);

/// Global transliteration preferences assembled from the individual settings.
final globalReadingPrefsProvider = Provider<ReadingPrefs>(
  (ref) => ReadingPrefs(
    enabled: ref.watch(readingEnabledProvider),
    jaStyle: ref.watch(readingJaStyleProvider),
    zhStyle: ref.watch(readingZhStyleProvider),
    koStyle: ref.watch(readingKoStyleProvider),
    size: ref.watch(readingSizeProvider),
    source: ref.watch(readingSourceProvider),
    aiPlugin: ref.watch(readingAiPluginProvider),
  ),
);

/// Per-track override row from `track_reading_prefs`; emits
/// [TrackReadingOverride.empty] when the track inherits global settings.
final trackReadingOverrideProvider = StreamProvider.autoDispose
    .family<TrackReadingOverride, TrackId>(
      (ref, id) => ref.watch(readingPrefsStoreProvider).watch(id),
    );

/// Effective transliteration preferences for `(trackId, lang)`: stays
/// [AsyncLoading] until the per-track override stream resolves, propagates read
/// errors as [AsyncError], and passes `lang` to [TrackReadingOverride.applyTo]
/// so a per-track `off` style only disables that language.
final readingPrefsProvider = Provider.autoDispose
    .family<AsyncValue<ReadingPrefs>, (TrackId, String? lang)>((ref, key) {
      final (id, lang) = key;
      final global = ref.watch(globalReadingPrefsProvider);
      final overrideAsync = ref.watch(trackReadingOverrideProvider(id));
      final trackLang = _parseReadingLang(lang);
      return overrideAsync.whenData(
        (override) => override.applyTo(global, trackLang: trackLang),
      );
    });

ReadingLang? _parseReadingLang(String? lang) {
  if (lang == null) return null;
  final primary = lang.trim().toLowerCase().split(RegExp(r'[-_]')).first;
  for (final v in ReadingLang.values) {
    if (v.bcp47 == primary) return v;
  }
  return null;
}
