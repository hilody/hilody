import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database_usage.dart';
import '../../database/state/database_providers.dart';
import '../../foundation/domain/stored_data.dart';
import '../data/online/online_lyrics_storage.dart';
import '../data/translation/translation_storage.dart';
import 'reading/lyrics_reading_provider.dart';

/// The lyrics categories of the storage page; the transliterations are
/// `readingCacheProvider`.
final onlineLyricsStorageProvider = Provider<StoredData>(
  (ref) => OnlineLyricsStorage(ref.watch(appDatabaseProvider)),
);

final translationStorageProvider = Provider<StoredData>(
  (ref) => TranslationStorage(ref.watch(appDatabaseProvider)),
);

/// The library, playlists and listening history: the database without the
/// lyrics caches. Declared here because this module knows all three of them.
final libraryDataProvider = Provider<StoredData>(
  (ref) => DatabaseUsage(
    ref.watch(appDatabaseProvider),
    cachesInside: [
      ref.watch(onlineLyricsStorageProvider),
      ref.watch(translationStorageProvider),
      ref.watch(readingCacheProvider),
    ],
  ),
);
