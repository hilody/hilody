import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/fake_dict_catalog.dart';
import '../data/fake_romanizer.dart';
import '../domain/dict_status.dart';
import '../domain/romanizer.dart';

/// On-device transliteration engine; defaults to [FakeRomanizer] until Phase 4
/// wires the Rust implementation.
final romanizerProvider = Provider<Romanizer>((ref) => const FakeRomanizer());

/// On-device dictionary catalog; defaults to [FakeDictCatalog] until Phase 3
/// wires the real downloader and storage.
final dictCatalogProvider = Provider<DictCatalog>(
  (ref) => const FakeDictCatalog(),
);

/// Current dictionary status for [lang], re-emitted on download/removal changes.
final dictStatusProvider = StreamProvider.autoDispose
    .family<DictStatus, ReadingLang>(
      (ref, lang) => ref.watch(dictCatalogProvider).watch(lang),
    );
