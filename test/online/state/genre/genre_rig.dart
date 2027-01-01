import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:flutter_test/flutter_test.dart' show addTearDown;
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/online/domain/contract/genre_list.dart';
import 'package:hilody/src/online/domain/contract/script_call.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/genre/genre_key.dart';
import 'package:hilody/src/online/state/genre/genre_list_controller.dart';
import 'package:hilody/src/online/state/genre/genre_list_state.dart';
import 'package:hilody/src/online/state/paged/paged_page_controller.dart';
import 'package:hilody/src/online/state/paged/paged_page_state.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/state/paged/paged_key.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../../support/memory_settings_store.dart';
import '../../ui/online_ui_support.dart'
    show TestConfigStatus, audius, configStatus, sourceId, testConfigStatus;
import '../browse/browse_test_support.dart'
    show FakeBrowse, browseKey, testScripts;

export '../browse/browse_test_support.dart'
    show browseKey, flatPage, pageOk, sectionPage, settle, testScripts, track;

final genreKey = genrePageKey(browseKey, 'lofi');

OnlineGenre genreOf(String title, {String? group, String input = 'in'}) =>
    OnlineGenre(
      title: title,
      group: group,
      call: ScriptCall(
        installId: sourceId,
        script: 'music.genre',
        input: input,
      ),
    );

OnlineResult<GenreListRead> genresOk(List<GenreGroup> groups) =>
    OnlineOk(GenreListRead(GenreList(groups)));

/// A genre list or genre page of the test plugin with a [FakeBrowse] and no
/// settings to fill (or one missing, with [configMissing]). [T] is the state
/// type of the provider under test.
class GenreRig<T> {
  GenreRig({
    required this.provider,
    bool configMissing = false,
    PluginRow? row,
    List<Override> overrides = const [],
  }) {
    container = ProviderContainer(
      overrides: [
        onlineBrowseClientProvider.overrideWithValue(client),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        deviceIdProvider.overrideWithValue('test-device'),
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

  final ProviderListenable<T> provider;
  final client = FakeBrowse();
  late final ProviderContainer container;
  ProviderSubscription<T>? _sub;

  T get state => container.read(provider);

  /// Starts the page and keeps it alive like a visible widget would.
  void open() => _sub ??= container.listen(provider, (_, _) {});

  void close() {
    _sub?.close();
    _sub = null;
  }

  /// The page is covered: no visible listener (Riverpod pauses it).
  void hide() => _sub!.pause();

  void show() => _sub!.resume();

  void setConfig(AsyncValue<PluginConfigStatus?> v) =>
      container.read(testConfigStatus.notifier).set(v);
}

class ListRig extends GenreRig<GenreListState> {
  ListRig({super.configMissing, super.row})
    : super(provider: onlineGenreListProvider(browseKey));

  OnlineGenreListController get controller =>
      container.read(onlineGenreListProvider(browseKey).notifier);
}

ListRig listRig({bool configMissing = false, PluginRow? row}) =>
    ListRig(configMissing: configMissing, row: row);

class PageRig extends GenreRig<PagedPageState> {
  PageRig({super.configMissing, super.row, PagedKey? key})
    : key = key ?? genreKey,
      super(provider: onlinePagedPageProvider(key ?? genreKey));

  final PagedKey key;

  OnlinePagedPageController get controller =>
      container.read(onlinePagedPageProvider(key).notifier);

  PagedPageLoaded get loaded => state as PagedPageLoaded;
}
