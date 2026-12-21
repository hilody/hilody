import '../domain/dict_status.dart';
import '../domain/romanizer.dart';

/// Placeholder [DictCatalog] used until Phase 3 dictionary downloads land.
/// Reports every language dictionary as [DictNotDownloaded].
class FakeDictCatalog implements DictCatalog {
  const FakeDictCatalog();

  @override
  DictStatus statusOf(ReadingLang lang) => const DictNotDownloaded();

  @override
  Stream<DictStatus> watch(ReadingLang lang) =>
      Stream<DictStatus>.value(const DictNotDownloaded());

  @override
  Future<void> download(ReadingLang lang) async {}

  @override
  Future<void> cancel(ReadingLang lang) async {}

  @override
  Future<void> remove(ReadingLang lang) async {}
}
