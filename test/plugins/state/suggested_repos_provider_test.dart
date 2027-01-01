import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/domain/catalog/suggested_repo.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/plugins/state/suggested_repos_provider.dart';

import '../../database/support/test_db.dart';
import '../../screens/plugins/support/plugin_fixtures.dart' show liveRow;
import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
import '../../support/suggested_repos.dart';
import '../../support/test_app_paths.dart';
import '../data/services_test_support.dart';

const _plugins =
    'https://raw.githubusercontent.com/hilody/hilody-plugins/main/plugins.json';
const _listUrl = 'https://lists.example.com/suggested-repos.json';
const _basic =
    'https://raw.githubusercontent.com/hilody/hilody-plugins/main/plugins-basic.json';

Future<Result<FetchResult, FetchFailure>> _offline(Uri _) async =>
    const Err(FetchFailure(FetchFailureKind.network));

Uint8List _list(String name) => utf8.encode(
  jsonEncode({
    'version': 1,
    'repos': [
      {
        'name': name,
        'url': 'https://one.example.com/plugins.json',
        'contains': ['plugin'],
      },
    ],
  }),
);

RepoView _added(String url) =>
    RepoView(id: 1, name: 'r', url: url, pluginCount: 1);

PluginRow _from(String url) =>
    liveRow('p').copyWith(repoUrl: Value<String?>(url));

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('suggested_state'));
  tearDown(() => root.deleteSync(recursive: true));

  /// Every list the provider hands out, in order, once there are [lists] of
  /// them and the download was asked for.
  Future<List<List<String>>> load(FakeFetcher fetcher, {int lists = 1}) async {
    final container = ProviderContainer(
      overrides: [
        suggestedReposUrlProvider.overrideWithValue(Uri.parse(_listUrl)),
        pluginFetcherProvider.overrideWithValue(fetcher),
        appPathsProvider.overrideWithValue(TestAppPaths.under(root)),
      ],
    );
    addTearDown(container.dispose);
    final seen = <List<String>>[];
    container.listen(suggestedReposProvider, (_, next) {
      expect(next.hasError, isFalse);
      final value = next.value;
      if (value != null) seen.add([for (final r in value) r.name]);
    }, fireImmediately: true);
    await until(() => fetcher.calls.isNotEmpty && seen.length >= lists);
    await pumpEventQueue();
    return seen;
  }

  const builtIn = ['Hilody skin', 'Hilody Plugins', 'Hilody skill'];

  test('nothing kept and no network: nothing', () async {
    final fetcher = FakeFetcher(_offline);
    expect(await load(fetcher), [<String>[]]);
    expect(fetcher.calls.single.uri, Uri.parse(_listUrl));
  });

  test('no address in the build: nothing, and no request', () async {
    File('${root.path}/cache/suggested-repos.json')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_list('Kept'));
    final fetcher = FakeFetcher(_offline);
    final container = ProviderContainer(
      overrides: [
        pluginFetcherProvider.overrideWithValue(fetcher),
        appPathsProvider.overrideWithValue(TestAppPaths.under(root)),
      ],
    );
    addTearDown(container.dispose);
    container.listen(suggestedReposProvider, (_, _) {});
    await pumpEventQueue();
    expect(container.read(suggestedReposProvider).value, isEmpty);
    expect(fetcher.calls, isEmpty);
  });

  test('only a usable https address counts', () {
    for (final bad in ['', 'http://a.example.com/l.json', 'https://', 'x']) {
      expect(suggestedReposAddress(bad), isNull, reason: bad);
    }
    expect(suggestedReposAddress(_listUrl), Uri.parse(_listUrl));
  });

  test('the build config names a usable address', () {
    final config = jsonDecode(
      File('tool/build_config.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final value = config['HILODY_SUGGESTED_REPOS'];
    expect(value, isA<String>());
    expect(suggestedReposAddress(value! as String), isNotNull);
  });

  test('no network: the kept list', () async {
    File('${root.path}/cache/suggested-repos.json')
      ..createSync(recursive: true)
      ..writeAsBytesSync(_list('Kept'));
    expect(await load(FakeFetcher(_offline)), [
      ['Kept'],
    ]);
  });

  test('the list from the network follows the kept one', () async {
    final fetcher = FakeFetcher((_) async => served(_list('Fresh')));
    expect(await load(fetcher, lists: 2), [
      <String>[],
      ['Fresh'],
    ]);
  });

  test('a refresh of all repositories loads the list again', () async {
    var name = 'First';
    var online = true;
    final fetcher = FakeFetcher(
      (uri) async => online ? served(_list(name)) : _offline(uri),
    );
    final db = openTestDb();
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        suggestedReposUrlProvider.overrideWithValue(Uri.parse(_listUrl)),
        pluginFetcherProvider.overrideWithValue(fetcher),
        appPathsProvider.overrideWithValue(TestAppPaths.under(root)),
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
      ],
    );
    addTearDown(container.dispose);
    container.listen(suggestedReposProvider, (_, _) {});
    List<String> names() => [
      for (final r
          in container.read(suggestedReposProvider).value ??
              const <SuggestedRepo>[])
        r.name,
    ];
    await until(() => names().contains('First'));
    name = 'Second';
    await container.read(storeOpsProvider).refreshAll();
    await until(() => names().contains('Second'));
    online = false;
    await container.read(storeOpsProvider).refreshAll();
    await until(() => fetcher.calls.length == 3);
    await pumpEventQueue();
    expect(names(), ['Second']);
    // Nor when the kept copy no longer reads.
    File('${root.path}/cache/suggested-repos.json').writeAsStringSync('broken');
    await container.read(storeOpsProvider).refreshAll();
    await until(() => fetcher.calls.length == 4);
    await pumpEventQueue();
    expect(names(), ['Second']);
  });

  group('left to show', () {
    var urls = <String, String>{};
    Future<List<String>> left({
      Stream<List<RepoView>>? repos,
      List<RepoView> added = const [],
      List<PluginRow> live = const [],
      bool pluginsRead = true,
      List<SuggestedRepo> list = testSuggestedRepos,
    }) async {
      final container = ProviderContainer(
        overrides: [
          suggestedReposProvider.overrideWith(
            (ref) => Stream<List<SuggestedRepo>>.value(list),
          ),
          repoViewsProvider.overrideWithValue(
            repos == null ? AsyncData(added) : const AsyncLoading(),
          ),
          installedPluginsProvider.overrideWith(
            (ref) => pluginsRead
                ? Stream.value(live)
                : StreamController<List<PluginRow>>().stream,
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(repoSuggestionsProvider, (_, _) {});
      await pumpEventQueue();
      final shown = container.read(repoSuggestionsProvider);
      urls = {for (final r in shown) r.name: r.url};
      return [for (final r in shown) r.name];
    }

    test('an added repository is hidden', () async {
      expect(await left(), builtIn);
      expect(await left(added: [_added(_basic)]), [
        'Hilody skin',
        'Hilody skill',
      ]);
    });

    test('an added repository that holds the same hides it', () async {
      expect(await left(added: [_added(_plugins)]), [
        'Hilody skin',
        'Hilody skill',
      ]);
    });

    test('the address GitHub gives for Raw hides it too', () async {
      const repos = 'https://raw.githubusercontent.com/hilody/';
      expect(
        await left(
          added: [_added('${repos}hilody-skins/refs/heads/main/skins.json')],
        ),
        ['Hilody Plugins', 'Hilody skill'],
      );
      for (final file in ['plugins-basic.json', 'plugins.json']) {
        final url = '${repos}hilody-plugins/refs/heads/main/$file';
        expect(await left(added: [_added(url)]), [
          'Hilody skin',
          'Hilody skill',
        ], reason: file);
      }
    });

    test(
      'a removed repository is offered again while its plugins stay',
      () async {
        final live = [_from(_basic)];
        expect(await left(added: [_added(_basic)], live: live), [
          'Hilody skin',
          'Hilody skill',
        ]);
        expect(await left(live: live), builtIn);
      },
    );

    const covering =
        'https://raw.githubusercontent.com/hilody/hilody-plugins/main/plugins.json';
    const refsBasic =
        'https://raw.githubusercontent.com/hilody/hilody-plugins/refs/heads/main/plugins-basic.json';
    for (final (name, installed, offered) in [
      ('the covering address', [covering], covering),
      ('its own address first', [covering, _basic], _basic),
      ('list order, not plugin order', [refsBasic, covering], covering),
    ]) {
      test('plugins left over are offered under $name', () async {
        await left(live: [for (final url in installed) _from(url)]);
        expect(urls['Hilody Plugins'], offered);
      });
    }

    test('two entries under one address are offered once', () async {
      const other = SuggestedRepo(
        name: 'Other plugins',
        url: 'https://example.com/other.json',
        kinds: {SuggestedRepoKind.plugin},
        coveredBy: {covering},
      );
      final list = [...testSuggestedRepos, other];
      expect(await left(list: list), [...builtIn, 'Other plugins']);
      expect(await left(list: list, live: [_from(covering)]), builtIn);
    });

    test('empty until the repositories and the plugins are read', () async {
      expect(await left(repos: const Stream.empty()), isEmpty);
      expect(await left(pluginsRead: false), isEmpty);
    });
  });
}
