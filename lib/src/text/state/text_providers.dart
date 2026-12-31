import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../foundation/domain/stored_data.dart';
import '../../platform/state/platform_providers.dart';
import '../../plugins/data/net/fetcher.dart';
import '../data/dict_catalog_client.dart';
import '../data/dict_downloader.dart';
import '../data/dict_engine.dart';
import '../data/dictionary_files.dart';
import '../data/dict_storage.dart';
import '../data/romanizer_native.dart';
import '../domain/dict_status.dart';
import '../domain/romanizer.dart';

/// On-device transliteration engine (`hilody_text` over the bridge). It takes
/// any text with its language, not only the original lyrics of a song.
final romanizerProvider = Provider<Romanizer>(
  (ref) => RomanizerNative(dictionaries: () => ref.read(dictEngineProvider)),
);

class _MemoryPressure with WidgetsBindingObserver {
  _MemoryPressure(this.onPressure);

  final void Function() onPressure;

  @override
  void didHaveMemoryPressure() => onPressure();
}

/// Version of the engine behind [romanizerProvider].
final textEngineVersionProvider = Provider<String>(
  (ref) => textEngineVersion(),
);

/// The bridge calls of the dictionary lifecycle; a seam for tests.
final dictNativeProvider =
    Provider<
      ({
        Map<ReadingLang, LoadDictionary> loaders,
        UnloadDictionary unload,
        int Function() formatVersion,
      })
    >(
      (ref) => (
        loaders: nativeDictLoaders,
        unload: nativeDictUnload,
        formatVersion: dictionaryFormatVersion,
      ),
    );

/// The files on disk and what the engine holds of them, built together: each
/// calls the other.
final _dictRuntimeProvider =
    Provider<({DictStorage storage, DictEngine engine})>((ref) {
      late final DictStorage storage;
      final bridge = ref.watch(dictNativeProvider);
      final engine = DictEngine(
        storage: () => storage,
        loaders: bridge.loaders,
        unload: bridge.unload,
      );
      storage = DictStorage(
        ref.watch(appPathsProvider).dataDir,
        engine.release,
        resume: engine.resume,
      );
      final pressure = _MemoryPressure(() => unawaited(engine.releaseUnused()));
      WidgetsBinding.instance.addObserver(pressure);
      ref.onDispose(() {
        WidgetsBinding.instance.removeObserver(pressure);
        engine.dispose();
      });
      return (storage: storage, engine: engine);
    });

final dictEngineProvider = Provider<DictEngine>(
  (ref) => ref.watch(_dictRuntimeProvider).engine,
);

/// The signed `dicts-v1` release and its packages are live.
const dictionariesPublished = true;
final dictionariesPublishedProvider = Provider<bool>(
  (ref) => dictionariesPublished,
);

/// Only the prompt is gated by publication. Settings always use disk state.
final dictCatalogProvider = Provider<DictCatalog>((ref) {
  final (:storage, :engine) = ref.watch(_dictRuntimeProvider);
  final client = DictCatalogClient(
    fetcher: HttpFetcher(),
    cache: storage.cache,
    formatVersion: ref.watch(dictNativeProvider).formatVersion,
  );
  final catalog = DictDownloader(client, storage, broken: engine.isBroken);
  engine.onLoadFailed = catalog.loadFailed;
  ref.onDispose(catalog.dispose);
  return catalog;
});

/// Current dictionary status for [lang], re-emitted on download/removal changes.
final dictStatusProvider = StreamProvider.autoDispose
    .family<DictStatus, ReadingLang>(
      (ref, lang) => ref.watch(dictCatalogProvider).watch(lang),
    );

/// The same files, as a category of the storage page.
final dictionaryStorageProvider = Provider<StoredData>(_dictionaryFiles);

DictionaryFiles _dictionaryFiles(Ref ref) => DictionaryFiles(
  ref.watch(_dictRuntimeProvider).storage,
  ref.watch(dictCatalogProvider),
);

/// Whether any dictionary is on disk; the storage page has no row without one.
final hasDictionaryProvider = Provider.autoDispose<bool>((ref) {
  for (final lang in ReadingLang.values.where((l) => l.needsDictionary)) {
    // Asked again after every download and removal.
    ref.watch(dictStatusProvider(lang));
  }
  try {
    return !_dictionaryFiles(ref).isEmpty;
  } on Object {
    // No data directory (a test) or an unreadable one: no row.
    return false;
  }
});

/// Version of [lang]'s installed dictionary, null without one. Changes when one
/// is installed, replaced, removed or found broken, so readers recompute.
final installedDictProvider = Provider.autoDispose.family<String?, ReadingLang>(
  (ref, lang) {
    ref.watch(dictStatusProvider(lang));
    try {
      final status = ref.watch(dictCatalogProvider).statusOf(lang);
      return status is DictDownloaded ? status.version ?? '' : null;
    } on Object {
      // No catalog (no data directory in a test): nothing is installed.
      return null;
    }
  },
);
