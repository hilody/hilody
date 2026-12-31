import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/database_usage.dart';
import '../../database/state/database_providers.dart';
import '../../foundation/domain/stored_data.dart';
import '../data/online/online_lyrics_storage.dart';
import '../data/translation/translation_storage.dart';

/// The lyrics categories of the storage page; the transliterations are
/// `readingCacheProvider`.
final onlineLyricsStorageProvider = Provider<StoredData>(
  (ref) => OnlineLyricsStorage(ref.watch(appDatabaseProvider)),
);

final translationStorageProvider = Provider<StoredData>(
  (ref) => TranslationStorage(ref.watch(appDatabaseProvider)),
);

/// The whole database, lyrics caches included: the storage page takes those
/// out for its library row, so no cache is measured twice.
final databaseUsageProvider = Provider<StoredData>(
  (ref) => DatabaseUsage(ref.watch(appDatabaseProvider)),
);
