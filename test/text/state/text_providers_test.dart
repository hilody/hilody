import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/text/data/fake_dict_catalog.dart';
import 'package:hilody/src/text/data/fake_romanizer.dart';
import 'package:hilody/src/text/domain/dict_status.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/state/text_providers.dart';

void main() {
  group('text providers defaults', () {
    late ProviderContainer container;

    setUp(() => container = ProviderContainer());
    tearDown(() => container.dispose());

    test(
      'romanizerProvider defaults to FakeRomanizer returning empty map',
      () async {
        final romanizer = container.read(romanizerProvider);
        expect(romanizer, isA<FakeRomanizer>());

        final readings = await romanizer.read(const [
          '夜空の星',
          '바람이 불어',
        ], ReadingLang.ja);
        expect(readings.lines, isEmpty);
        expect(readings.usedDictionary, isFalse);
      },
    );

    test('dictCatalogProvider defaults to FakeDictCatalog reporting not downloaded', () async {
      final catalog = container.read(dictCatalogProvider);
      expect(catalog, isA<FakeDictCatalog>());

      for (final lang in ReadingLang.values) {
        expect(catalog.statusOf(lang), const DictNotDownloaded());
        final sub = container.listen(dictStatusProvider(lang), (_, _) {});
        addTearDown(sub.close);
        final status = await container.read(dictStatusProvider(lang).future);
        expect(status, const DictNotDownloaded());
      }

      // No-op actions complete cleanly.
      await catalog.download(ReadingLang.ja);
      await catalog.cancel(ReadingLang.ja);
      await catalog.remove(ReadingLang.ja);
      expect(catalog.statusOf(ReadingLang.ja), const DictNotDownloaded());
    });
  });
}
