import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/state/platform_providers.dart';
import '../../plugins/data/net/fetcher.dart';
import '../data/dict_catalog_client.dart';
import '../data/dict_downloader.dart';
import '../data/dict_storage.dart';
import '../data/romanizer_native.dart';
import '../domain/dict_status.dart';
import '../domain/romanizer.dart';

/// On-device transliteration engine (`hilody_text` over the bridge). It takes
/// any text with its language, not only the original lyrics of a song.
final romanizerProvider = Provider<Romanizer>((ref) => RomanizerNative());

// shortcut: enable once the signed dicts-v1 release and its packages are live.
const dictionariesPublished = false;
final dictionariesPublishedProvider = Provider<bool>(
  (ref) => dictionariesPublished,
);

/// Only the prompt is gated by publication. Settings always use disk state.
final dictCatalogProvider = Provider<DictCatalog>((ref) {
  // shortcut: Phase 4 connects unload(lang) and dictionary_format_version()
  // from the engine bridge. Until then nothing maps the files, so the empty
  // release callback is safe.
  final storage = DictStorage(
    ref.watch(appPathsProvider).dataDir,
    (_) async {},
  );
  final client = DictCatalogClient(
    fetcher: HttpFetcher(),
    cache: storage.cache,
    formatVersion: 3,
  );
  final catalog = DictDownloader(client, storage);
  ref.onDispose(catalog.dispose);
  return catalog;
});

/// Current dictionary status for [lang], re-emitted on download/removal changes.
final dictStatusProvider = StreamProvider.autoDispose
    .family<DictStatus, ReadingLang>(
      (ref, lang) => ref.watch(dictCatalogProvider).watch(lang),
    );
