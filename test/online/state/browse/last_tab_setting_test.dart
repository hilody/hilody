import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/tables.dart' show PluginRow;
import 'package:kanaru/src/online/state/browse/last_tab_setting.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';

import '../../../support/memory_settings_store.dart';
import '../../ui/online_ui_support.dart' show audiusInstalled;

void main() {
  test('decode reads a map of strings and refuses other shapes', () {
    expect(LastTabs.decode({'a': 'Hot'}).titles, {'a': 'Hot'});
    expect(() => LastTabs.decode([]), throwsFormatException);
    expect(() => LastTabs.decode({'a': 1}), throwsFormatException);
    expect(
      () => LastTabs.decode({for (var i = 0; i < 51; i++) 'k$i': 't'}),
      throwsFormatException,
    );
  });

  test('a refused value is never named in the error', () {
    for (final bad in <Object>[
      ['secret-install'],
      {'secret-install': 1},
    ]) {
      try {
        LastTabs.decode(bad);
        fail('should throw');
      } on FormatException catch (e) {
        expect(e.toString(), isNot(contains('secret')));
      }
    }
  });

  test('remember moves the source to the newest place, capped at 50', () {
    var t = const LastTabs();
    for (var i = 0; i < 50; i++) {
      t = t.remember('k$i', 't');
    }
    t = t.remember('k0', 'New');
    expect(t.titles.keys.last, 'k0');
    expect(t.titles['k0'], 'New');
    t = t.remember('extra', 't');
    expect(t.titles.length, 50);
    expect(t.titles.containsKey('k1'), isFalse);
  });

  test('prunedTo keeps installed sources only', () {
    final t = const LastTabs({'a': '1', 'b': '2'}).prunedTo({'b'});
    expect(t.titles, {'b': '2'});
  });

  group('provider', () {
    ProviderContainer make(
      MemorySettingsStore store,
      Stream<List<PluginRow>> installed,
    ) {
      final c = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          installedPluginsProvider.overrideWith((ref) => installed),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('a bad stored value falls back to the default', () {
      final store = MemorySettingsStore();
      store.write('online.lastTabs', 'oops');
      final c = make(store, const Stream.empty());
      expect(c.read(lastTabsProvider).titles, isEmpty);
    });

    test(
      'remember writes and prunes to installed sources when known',
      () async {
        final store = MemorySettingsStore();
        await store.write('online.lastTabs', {'gone': 'Old'});
        final c = make(store, Stream.value([audiusInstalled()]));
        c.listen(installedPluginsProvider, (_, _) {});
        await Future<void>.delayed(Duration.zero);
        final id = audiusInstalled().installId;
        c.read(lastTabsProvider.notifier).remember(id, 'Hot');
        expect(c.read(lastTabsProvider).titles, {id: 'Hot'});
        expect(store.read('online.lastTabs'), {id: 'Hot'});
      },
    );

    test('with the installed list unknown nothing is pruned', () {
      final store = MemorySettingsStore();
      store.write('online.lastTabs', {'other': 'Old'});
      final c = make(store, const Stream.empty());
      c.read(lastTabsProvider.notifier).remember('x', 'Hot');
      expect(c.read(lastTabsProvider).titles, {'other': 'Old', 'x': 'Hot'});
    });
  });
}
