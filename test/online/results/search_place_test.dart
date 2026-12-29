import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/results/search_place.dart';
import 'package:hilody/src/online/state/results/search_place_setting.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';

import '../../support/memory_settings_store.dart';

void main() {
  test('every place reads back as it was written', () {
    for (final place in const [
      AllPlaces(),
      LibraryPlace(),
      PluginPlace('a:b'),
      CloudPlace('acc'),
    ]) {
      expect(SearchPlace.decode(place.encode()), place);
    }
    for (final bad in ['', 'plugin', 'plugin:', 'cloud:', 'other:x']) {
      expect(SearchPlace.decode(bad), const LibraryPlace(), reason: bad);
    }
  });

  test('only a source that can play is used; the rest is the library', () {
    expect(
      usablePlace(const PluginPlace('yt'), ['au', 'yt']),
      const PluginPlace('yt'),
    );
    for (final place in const [PluginPlace('gone'), CloudPlace('acc')]) {
      expect(
        usablePlace(place, ['yt']),
        const LibraryPlace(),
        reason: '$place',
      );
    }
  });

  test('every place holds only while a source can play', () {
    expect(usablePlace(const AllPlaces(), ['yt']), const AllPlaces());
    expect(usablePlace(const AllPlaces(), const []), const LibraryPlace());
  });

  test('a cloud account holds, and every place with it, while it can be '
      'searched', () {
    for (final place in const [CloudPlace('acc'), AllPlaces()]) {
      expect(
        usablePlace(place, const [], cloudUids: const ['acc']),
        place,
        reason: '$place',
      );
    }
    expect(
      usablePlace(const CloudPlace('gone'), ['yt'], cloudUids: const ['acc']),
      const LibraryPlace(),
    );
  });

  test('the setting stores the choice and survives a bad value', () async {
    final store = MemorySettingsStore();
    ProviderContainer open() {
      final c = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(c.dispose);
      return c;
    }

    expect(open().read(searchPlaceProvider), const AllPlaces());
    await open()
        .read(searchPlaceProvider.notifier)
        .set(const PluginPlace('yt'));
    expect(store.read('search.place'), 'plugin:yt');
    expect(open().read(searchPlaceProvider), const PluginPlace('yt'));
    await store.write('search.place', 7);
    expect(open().read(searchPlaceProvider), const AllPlaces());
    // A string it does not know is read, as the library.
    await store.write('search.place', 'nonsense');
    expect(open().read(searchPlaceProvider), const LibraryPlace());
  });
}
