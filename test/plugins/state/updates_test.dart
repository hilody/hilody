import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/updates_provider.dart';

import '../data/install_test_support.dart' show InstallHarness;
import '../data/services_test_support.dart' show served;
import '../data/store_test_support.dart';
import '../domain/plugin_test_support.dart';
import '../fixtures/catalog_support.dart';
import 'state_test_support.dart';

const _url = 'https://repo.example.com/plugins.json';

void main() {
  late StateHarness h;
  setUp(() => h = StateHarness());
  tearDown(() => h.dispose());

  Future<void> setUpRepo(
    List<Map<String, Object?>> entries, {
    String url = _url,
  }) async {
    final catalog = okCatalog(
      catalogJson([
        for (final e in entries)
          entryJson({
            'hosts': ['music.example.com'],
            ...e,
          }),
      ]),
      url: Uri.parse(url),
    );
    await h.container
        .read(pluginRepoRowsProvider)
        .add(
          url: url,
          name: 'Kho',
          catalogJson: encodeCatalog(catalog),
          addressKind: AddressKind.public,
          now: 1,
        );
  }

  Future<void> install(String slug, {String url = _url}) async {
    await h.started();
    await h.container
        .read(pluginRowsProvider)
        .installOrRevive(
          repoInstallId(url, slug),
          draftOf(packageOf(), 'v3-1'),
          PluginSource.repo(url, slug),
        );
  }

  Future<PluginUpdates> updates() async =>
      (await h.settled(updatesProvider)).requireValue;

  test('one list: new hosts count too, a refused kind does not', () async {
    await setUpRepo([
      {'slug': 'a', 'version': 4},
      {
        'slug': 'b',
        'version': 4,
        'hosts': ['music.example.com', 'new.example.com'],
      },
      {'slug': 'c'},
      {'slug': 'd', 'version': 4, 'type': 'translate'},
    ]);
    for (final s in ['a', 'b', 'c', 'd']) {
      await install(s);
    }

    final u = await updates();

    expect([for (final x in u.updates) x.entry.slug], ['a', 'b']);
    expect(u.count, 2);
  });

  test('a version that drops the AI mark is listed but not counted', () async {
    await setUpRepo([
      {
        'slug': 'a',
        'type': null,
        'scripts': ['translate.lines'],
        'version': 4,
      },
    ]);
    await h.started();
    await h.container
        .read(pluginRowsProvider)
        .installOrRevive(
          repoInstallId(_url, 'a'),
          draftOf(packageOf(aiManifest(), {'src/translate.js': 'x'}), 'v1-1'),
          PluginSource.repo(_url, 'a'),
        );

    final u = await updates();

    expect(u.updates, hasLength(1));
    expect(u.count, 0);
  });

  // The row of an update opens the update screen with this package.
  test('prepareUpdate holds the new version of that plugin', () async {
    await h.dispose();
    final asked = <Uri>[];
    h = StateHarness(
      fetch: (url) async {
        asked.add(url);
        return served(InstallHarness.zipOf(version: 4));
      },
    );
    // An address, not a name: the download checks the repository's own host,
    // and a name would be looked up for real.
    const url = 'https://1.1.1.1/plugins.json';
    const path = 'https://cdn.example.com/b/plugin.zip';
    await setUpRepo([
      {'slug': 'a'},
      {'slug': 'b', 'version': 4, 'path': path},
    ], url: url);
    await install('a', url: url);
    await install('b', url: url);
    expect((await updates()).count, 1);
    final ops = h.container.read(installOpsProvider);

    final result = await ops.prepareUpdate(repoInstallId(url, 'b')).result;

    final held = (result as Ok<HeldPackage, PrepareFailure>).value;
    expect(asked, [Uri.parse(path)]);
    expect(held.installId, repoInstallId(url, 'b'));
    expect(held.package.manifest.version, 4);
    expect(held.review, isA<UpdateReview>());

    final none = await ops.prepareUpdate(repoInstallId(url, 'a')).result;
    expect((none as Err<HeldPackage, PrepareFailure>).error, isA<EntryGone>());
  });

  test('a streaming plugin without a slot is no update', () async {
    final entry = {
      'type': 'streaming',
      'version': 2,
      'hosts': ['www.youtube.com', '*.googlevideo.com'],
    };
    await setUpRepo([
      {'slug': 'a', ...entry},
      {'slug': 'b', ...entry},
      {'slug': 'c', ...entry},
    ]);
    await h.started();
    for (final s in ['a', 'b', 'c']) {
      await h.container
          .read(pluginRowsProvider)
          .installOrRevive(
            repoInstallId(_url, s),
            draftOf(
              packageOf(streamingManifest(), {'src/stream.js': 'x'}),
              'v1-1',
            ),
            PluginSource.repo(_url, s),
          );
    }

    final u = await updates();

    expect([for (final x in u.updates) x.entry.slug], ['a', 'b']);
    expect(u.count, 2);
  });

  test(
    'a streaming plugin without a slot follows the last-used sources',
    () async {
      final entry = {
        'type': 'streaming',
        'version': 2,
        'hosts': ['www.youtube.com', '*.googlevideo.com'],
      };
      await setUpRepo([
        {'slug': 'a', ...entry},
        {'slug': 'b', ...entry},
        {'slug': 'c', ...entry},
      ]);
      await h.started();
      for (final s in ['a', 'b', 'c']) {
        await h.container
            .read(pluginRowsProvider)
            .installOrRevive(
              repoInstallId(_url, s),
              draftOf(
                packageOf(streamingManifest(), {'src/stream.js': 'x'}),
                'v1-1',
              ),
              PluginSource.repo(_url, s),
            );
      }

      await h.settings.write('plugins.streamingSlot', [
        repoInstallId(_url, 'c'),
        repoInstallId(_url, 'b'),
      ]);
      final u = await updates();

      expect([
        for (final x in u.updates) x.entry.slug,
      ], unorderedEquals(['b', 'c']));
      expect(u.count, 2);
    },
  );

  test('a plugin from a removed repository has no update', () async {
    await install('a');
    expect((await updates()).count, 0);
  });

  test('updating ids follow the work in flight', () async {
    final actions = h.container.read(pluginActionsProvider);
    expect(await h.settled(updatingIdsProvider), isEmpty);
    // The work ends when the test says so, not after a real-time delay.
    final gate = Completer<void>();
    final done = actions.activity.track('plugin-x', () => gate.future);
    expect(await h.settled(updatingIdsProvider), {'plugin-x'});
    gate.complete();
    await done;
    expect(await h.settled(updatingIdsProvider), isEmpty);
  });

  test('a database error is the error state', () async {
    final failing = StateHarness(
      more: [
        installedPluginsProvider.overrideWith(
          (ref) => Stream<List<PluginRow>>.error(StateError('db gone')),
        ),
      ],
    );
    addTearDown(failing.dispose);
    expect((await failing.settled(updatesProvider)).hasError, isTrue);
  });
}
