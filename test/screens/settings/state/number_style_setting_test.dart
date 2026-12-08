import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/screens/settings/state/display_settings.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../support/memory_settings_store.dart';

ProviderContainer _container(MemorySettingsStore store) {
  final c = ProviderContainer(
    overrides: [settingsStoreProvider.overrideWithValue(store)],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('the key and the stored names are fixed', () {
    expect(numberStyleSetting.key, 'library.number_style');
    // Literals on purpose: the stored value is the member name, so renaming a
    // member of the enum must fail here.
    expect(numberStyleSetting.encode(KRowNumberStyle.onCover), 'onCover');
    expect(numberStyleSetting.encode(KRowNumberStyle.column), 'column');
    expect(numberStyleSetting.decode('onCover'), KRowNumberStyle.onCover);
    expect(numberStyleSetting.decode('column'), KRowNumberStyle.column);
  });

  test('nothing stored: on the cover', () {
    final c = _container(MemorySettingsStore());
    expect(c.read(numberStyleProvider), KRowNumberStyle.onCover);
  });

  test('both names stored are read', () async {
    final store = MemorySettingsStore();
    await store.write('library.number_style', 'column');
    expect(_container(store).read(numberStyleProvider), KRowNumberStyle.column);
    await store.write('library.number_style', 'onCover');
    expect(
      _container(store).read(numberStyleProvider),
      KRowNumberStyle.onCover,
    );
  });

  test(
    'an unknown name or a value of another type gives the default',
    () async {
      for (final junk in <Object>[
        'grid',
        '',
        'Column',
        1,
        true,
        1.5,
        ['column'],
      ]) {
        final store = MemorySettingsStore();
        await store.write('library.number_style', junk);
        expect(
          _container(store).read(numberStyleProvider),
          KRowNumberStyle.onCover,
          reason: 'stored: $junk',
        );
      }
    },
  );

  test('a choice is written and read back by a new container', () async {
    final store = MemorySettingsStore();
    final first = _container(store);
    await first.read(numberStyleProvider.notifier).set(KRowNumberStyle.column);
    expect(first.read(numberStyleProvider), KRowNumberStyle.column);
    expect(store.read('library.number_style'), 'column');
    expect(_container(store).read(numberStyleProvider), KRowNumberStyle.column);
  });
}
