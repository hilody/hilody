import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../../media/domain/track_id.dart';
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
  ),
);

/// Per-track override row from `track_reading_prefs`; emits
/// [TrackReadingOverride.empty] when the track inherits global settings.
final trackReadingOverrideProvider = StreamProvider.autoDispose
    .family<TrackReadingOverride, TrackId>(
      (ref, id) => ref.watch(readingPrefsStoreProvider).watch(id),
    );

/// Effective transliteration preferences for [id]: global preferences with any
/// non-null per-track overrides from `track_reading_prefs` applied.
final readingPrefsProvider = Provider.autoDispose.family<ReadingPrefs, TrackId>(
  (ref, id) {
    final global = ref.watch(globalReadingPrefsProvider);
    final override =
        ref.watch(trackReadingOverrideProvider(id)).value ??
        TrackReadingOverride.empty;
    return override.applyTo(global);
  },
);
