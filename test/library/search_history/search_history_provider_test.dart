import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/state/search_history/search_history_provider.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';

import '../../support/memory_settings_store.dart';

void main() {
  late MemorySettingsStore store;

  ProviderContainer open() {
    final c = ProviderContainer(
      overrides: [settingsStoreProvider.overrideWithValue(store)],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() => store = MemorySettingsStore());

  test('every operation writes the store', () async {
    final c = open();
    final n = c.read(searchHistoryProvider.notifier);
    await n.record('Blinding Lights');
    await n.record('Levitating');
    expect(store.read('library.searchHistory'), [
      'Levitating',
      'Blinding Lights',
    ]);
    final i = await n.remove('Levitating');
    expect(i, 0);
    expect(store.read('library.searchHistory'), ['Blinding Lights']);
    await n.restore('Levitating', i);
    expect(c.read(searchHistoryProvider).entries, [
      'Levitating',
      'Blinding Lights',
    ]);
    await n.clear();
    expect(store.read('library.searchHistory'), isEmpty);
  });

  test('a blank query writes nothing', () async {
    final c = open();
    await c.read(searchHistoryProvider.notifier).record('  ');
    expect(store.read('library.searchHistory'), isNull);
  });

  test('reloads from the store', () async {
    await store.write('library.searchHistory', ['Shape of You', 'x', 5]);
    final c = open();
    expect(c.read(searchHistoryProvider).entries, ['Shape of You', 'x']);
  });

  test('a damaged stored value gives an empty history', () async {
    await store.write('library.searchHistory', {'oops': true});
    expect(open().read(searchHistoryProvider).entries, isEmpty);
  });
}
