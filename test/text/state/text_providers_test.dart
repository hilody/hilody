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
  TestWidgetsFlutterBinding.ensureInitialized();

  group('text providers defaults', () {
    late ProviderContainer container;
    late Directory data;
    late List<String> bridge;
    late bool loadFails;

    setUp(() async {
      final root = await Directory.systemTemp.createTemp();
      addTearDown(() => root.delete(recursive: true));
      data = TestAppPaths.single(root).dataDir;
      bridge = [];
      loadFails = false;
      container = ProviderContainer(
        overrides: [
          appPathsProvider.overrideWithValue(TestAppPaths.single(root)),
          dictNativeProvider.overrideWithValue((
            loaders: {
              for (final lang in [ReadingLang.ja, ReadingLang.zh])
                lang: (_) async {
                  bridge.add('load');
                  if (loadFails) throw StateError('corrupt');
                },
            },
            unload: (_) async => bridge.add('unload'),
          )),
        ],
      );
    });
    tearDown(() => container.dispose());

    test('romanizerProvider is the native engine', () {
      expect(container.read(romanizerProvider), isA<RomanizerNative>());
    });

    for (final lang in [ReadingLang.ja, ReadingLang.zh]) {
      group(lang.name, () {
        void install() {
          Directory('${data.path}/dicts/${lang.name}-dict/aaaaaaaa')
              .createSync(recursive: true);
          File('${data.path}/dicts/${lang.name}.json').writeAsStringSync(
            '{"id":"${lang.name}-dict","version":"aaaaaaaa","size":1}',
          );
        }

        test('memory pressure frees the loaded dictionary', () async {
          install();
          await container.read(dictEngineProvider).read(lang, () async {});
          TestWidgetsFlutterBinding.instance.handleMemoryPressure();
          await pumpEventQueue();
          expect(bridge, ['load', 'unload']);
        });

        test(
          'removing a dictionary unloads it and tells its readers',
          () async {
            install();
            final seen = <String?>[];
            container.listen(
              installedDictProvider(lang),
              (_, version) => seen.add(version),
              fireImmediately: true,
            );
            await container.read(dictEngineProvider).read(lang, () async {});
            await container.read(dictCatalogProvider).remove(lang);
            await pumpEventQueue();
            expect(bridge, ['load', 'unload']);
            expect(seen, ['aaaaaaaa', null]);
          },
        );

        test('a dictionary that does not load shows as an error', () async {
          install();
          File('${data.path}/dicts/${lang.name}-dict/aaaaaaaa.loading')
              .createSync();
          final engine = container.read(dictEngineProvider);
          final catalog = container.read(dictCatalogProvider);
          // The catalog already sees the marker; the engine must not load over it.
          await engine.read(lang, () async {});
          expect(bridge, isEmpty);
          expect(
            catalog.statusOf(lang),
            const DictError(DictErrorKind.loadFailed),
          );
        });

        test('a load the engine refuses reaches the catalog', () async {
          install();
          loadFails = true;
          final catalog = container.read(dictCatalogProvider);
          await container.read(dictEngineProvider).read(lang, () async {});
          expect(
            catalog.statusOf(lang),
            const DictError(DictErrorKind.loadFailed),
          );
        });
      });
    }

    test('disk catalog reports every language without a download', () async {
      final catalog = container.read(dictCatalogProvider);
      expect(catalog, isA<DictDownloader>());
      expect(container.read(dictionariesPublishedProvider), isTrue);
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
