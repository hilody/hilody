import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/text/data/dict_storage.dart';
import 'package:hilody/src/text/data/dictionary_files.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/state/text_providers.dart';

import '../../support/test_app_paths.dart';
import 'fake_dict_catalog.dart';

/// Removes from disk like the downloader, unless [stuck].
class _Catalog extends FakeDictCatalog {
  _Catalog(this.storage) : super(const {});
  final DictStorage storage;
  bool stuck = false;

  @override
  Future<void> remove(ReadingLang lang) async {
    if (!stuck) await storage.remove(lang);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory data;
  late DictStorage storage;
  late _Catalog catalog;
  late DictionaryFiles files;

  setUp(() {
    data = Directory.systemTemp.createTempSync('hilody_dict_files');
    storage = DictStorage(data, (_) async {});
    catalog = _Catalog(storage);
    files = DictionaryFiles(storage, catalog);
  });
  tearDown(() => data.deleteSync(recursive: true));

  void install() {
    Directory('${data.path}/dicts/unidic/abcdef01').createSync(recursive: true);
    File('${data.path}/dicts/ja.json')
        .writeAsStringSync('{"id":"unidic","version":"abcdef01","size":4096}');
  }

  test('measures what is installed and removes it', () async {
    expect(files.isEmpty, isTrue);
    install();
    expect(await files.sizeBytes(), 4096);
    await files.clear();
    expect(files.isEmpty, isTrue);
    expect(await files.sizeBytes(), 0);
  });

  test('the providers see the dictionary until it is cleared', () async {
    install();
    final container = ProviderContainer(
      overrides: [
        appPathsProvider.overrideWithValue(TestAppPaths.single(data)),
        dictNativeProvider.overrideWithValue((
          loaders: const {},
          unload: (_) async {},
          formatVersion: () => 1,
        )),
      ],
    );
    addTearDown(container.dispose);
    container.listen(hasDictionaryProvider, (_, _) {});
    expect(container.read(hasDictionaryProvider), isTrue);
    await container.read(dictionaryStorageProvider).clear();
    await pumpEventQueue();
    expect(container.read(hasDictionaryProvider), isFalse);
  });

  test('a dictionary the catalog kept is a failed clear', () async {
    install();
    catalog.stuck = true;
    await expectLater(files.clear(), throwsA(isA<FileSystemException>()));
  });
}
