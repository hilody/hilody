import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/state/browse/browse_key.dart';
import 'package:hilody/src/online/state/browse/source_page_controller.dart';
import 'package:hilody/src/online/state/browse/source_page_state.dart';
import 'package:hilody/src/online/state/browse/tab_state.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../../support/memory_settings_store.dart';
import '../../ui/online_ui_support.dart'
    show TestConfigStatus, audius, configStatus, sourceId, testConfigStatus;

import 'browse_fakes.dart';
import 'browse_fixtures.dart';
export 'browse_fakes.dart';
export 'browse_fixtures.dart';

/// What the scripts provider answers; change it with [set].
final testScripts = NotifierProvider<TestScripts, SourceScripts>(
  TestScripts.new,
);

class TestScripts extends Notifier<SourceScripts> {
  @override
  SourceScripts build() => SourceReady(browseScripts);

  void set(SourceScripts v) => state = v;
}

/// A page of the test plugin with a [FakeBrowse] and the settings in memory.
class BrowseRig {
  BrowseRig({
    bool configMissing = false,
    PluginRow? row,
    this.key = browseKey,
    List<Override> overrides = const [],
  }) {
    container = ProviderContainer(
      overrides: [
        onlineBrowseClientProvider.overrideWithValue(client),
        deviceIdProvider.overrideWithValue('test-device'),
        settingsStoreProvider.overrideWithValue(store),
        installedPluginsProvider.overrideWith((ref) => const Stream.empty()),
        onlineSourceScriptsProvider(sourceId)
            .overrideWith((ref) => ref.watch(testScripts)),
        installedPluginProvider(sourceId)
            .overrideWithValue(AsyncData(row ?? audius())),
        pluginConfigStatusProvider.overrideWith(
          (ref, id) => ref.watch(testConfigStatus),
        ),
        if (configMissing)
          testConfigStatus.overrideWith(
            () => TestConfigStatus(configStatus(missing: ['API key'])),
          ),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
  }

  final BrowseKey key;
  final client = FakeBrowse();
  final store = MemorySettingsStore();
  late final ProviderContainer container;
  ProviderSubscription<SourcePageState>? _sub;

  SourcePageController get controller =>
      container.read(sourcePageProvider(key).notifier);

  /// Starts the page and keeps it alive like a visible widget would.
  void open() {
    _sub ??= container.listen(sourcePageProvider(key), (_, _) {});
  }

  void close() {
    _sub?.close();
    _sub = null;
  }

  /// The page is covered: no visible listener (Riverpod pauses it).
  void hide() => _sub!.pause();

  void show() => _sub!.resume();

  /// Opens the page and answers `home` with [titles] as tabs.
  Future<void> openTabs(List<String> titles) async {
    open();
    await settle();
    client.homes.single.answer(homeTabs(titles));
    await settle();
  }

  SourcePageState get state => container.read(sourcePageProvider(key));

  SourcePageReady get ready => state as SourcePageReady;

  TabState tab(int i) => ready.tabs[i].state;

  TabLoaded loaded(int i) => tab(i) as TabLoaded;

  void setConfig(AsyncValue<PluginConfigStatus?> v) =>
      container.read(testConfigStatus.notifier).set(v);
}

/// Lets the microtask queue run.
Future<void> settle() => pumpEventQueue();
