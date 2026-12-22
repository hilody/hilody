import 'package:hilody/src/text/domain/dict_status.dart';
import 'package:hilody/src/text/domain/romanizer.dart';

class FakeDictCatalog implements DictCatalog {
  const FakeDictCatalog(this.statuses);

  final Map<ReadingLang, DictStatus> statuses;

  @override
  DictStatus statusOf(ReadingLang lang) =>
      statuses[lang] ?? const DictNotDownloaded();

  @override
  Stream<DictStatus> watch(ReadingLang lang) => Stream.value(statusOf(lang));

  @override
  Future<bool> download(ReadingLang lang) async => false;

  @override
  Future<void> cancel(ReadingLang lang) async {}

  @override
  Future<void> remove(ReadingLang lang) async {}
}
