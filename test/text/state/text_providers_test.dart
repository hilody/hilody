import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/text/data/dict_downloader.dart';
import 'package:hilody/src/text/data/romanizer_native.dart';
import 'package:hilody/src/text/domain/dict_status.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/state/text_providers.dart';

import '../../support/test_app_paths.dart';

void main() {
  group('text providers defaults', () {
    late ProviderContainer container;

    setUp(() async {
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      container = ProviderContainer(
        overrides: [
          appPathsProvider.overrideWithValue(TestAppPaths.single(root)),
        ],
      );
    });
    tearDown(() => container.dispose());

    test('romanizerProvider is the native engine', () {
      expect(container.read(romanizerProvider), isA<RomanizerNative>());
    });

    test('disk catalog is available before prompt publication', () async {
      final catalog = container.read(dictCatalogProvider);
      expect(catalog, isA<DictDownloader>());
      expect(container.read(dictionariesPublishedProvider), isFalse);
      for (final lang in ReadingLang.values) {
        final provider = dictStatusProvider(lang);
        final subscription = container.listen(provider, (_, _) {});
        addTearDown(subscription.close);
        final status = await container.read(provider.future);
        expect(status, isA<DictNotDownloaded>());
        expect(status, catalog.statusOf(lang));
      }
    });
  });
}
