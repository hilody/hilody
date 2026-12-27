import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/online/state/source/online_sources_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/plugins/data/install/streaming_gate.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/plugins/data/store/plugin_files.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/state/alerts_provider.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody/src/plugins/state/store_items_provider.dart';
import 'package:hilody/src/plugins/state/updates_provider.dart';

import '../fixtures/catalog_support.dart';
import 'remote_sources_support.dart';

const _url = 'https://repo.example.com/plugins.json';
const _slugs = ['a', 'b', 'c', 'd'];

class _FlakyFiles extends PluginFiles {
  _FlakyFiles(super.dataDir);

  var failing = false;

  @override
  Future<bool> exists(PluginRow row) async =>
      failing ? throw const FileSystemException('disk') : super.exists(row);
}

/// The screens and the player's gate on the same rows and folders, with no
/// scan started by hand and no Settings page open.
void main() {
  late SourceWorld w;
  late List<String> ids;

  PluginSource sourceOf(String slug) => PluginSource.repo(_url, slug);

  /// Four streaming plugins from one repository, oldest first, every one with
  /// a newer entry in the catalog (so a lock shows in the store and updates).
  Future<void> installAll() async {
    for (final slug in _slugs) {
      await w.install(repoInstallId(_url, slug), source: sourceOf(slug));
    }
    final catalog = okCatalog(
      catalogJson([
        for (final slug in _slugs)
          entryJson({
            'slug': slug,
            'type': 'streaming',
            'version': 99,
            'hosts': ['*.audius.co', 'cdn.example.com'],
          }),
      ]),
      url: Uri.parse(_url),
    );
    await w.container
        .read(pluginRepoRowsProvider)
        .add(
          url: _url,
          name: 'Kho',
          catalogJson: encodeCatalog(catalog),
          addressKind: AddressKind.public,
          now: 1,
        );
  }

  /// A gate on the same rows and folders that reports to nobody.
  StreamingGate plainGate() => StreamingGate(
    rows: w.container.read(pluginRowsProvider),
    files: w.container.read(pluginFilesProvider),
    unlocked: () => false,
  );

  Future<void> started() async {
    await w.container.read(pluginServicesProvider).queue.startup;
    await pumpEventQueue(times: 200);
  }

  setUp(() {
    w = SourceWorld();
    ids = [for (final slug in _slugs) repoInstallId(_url, slug)];
    addTearDown(w.dispose);
  });

  test('a slot holder whose folder is gone is seen by every screen at '
      'start', () async {
    await installAll();
    await w.loseFolder(ids.first);
    await w.restart();

    final sources = w.container.listen(remoteSourcesProvider, (_, _) {});
    final list = w.container.listen(onlineSourcesProvider, (_, _) {});
    final store = w.container.listen(storeItemsProvider, (_, _) {});
    final updates = w.container.listen(updatesProvider, (_, _) {});
    final alerts = w.container.listen(pluginAlertsProvider, (_, _) {});
    addTearDown(() {
      sources.close();
      list.close();
      store.close();
      updates.close();
      alerts.close();
    });
    await started();

    final gateLocked = await plainGate().lockedIds();
    // Not vacuous for a limit of 1 or 2: the lost plugin is out, the next
    // oldest is in.
    expect(gateLocked, contains(ids[0]));
    expect(gateLocked, isNot(contains(ids[1])));

    final rows = w.container.read(pluginRowsProvider);
    final lockedInList = <String>{};
    for (final id in ids) {
      final row = (await rows.byId(id))!;
      if (sources.read().stateOf(w.songOf(row)) == TrackSourceState.locked) {
        lockedInList.add(id);
      }
    }
    expect(lockedInList, gateLocked, reason: 'song rows');
    expect(list.read().requireValue.lockedIds, gateLocked, reason: 'sources');
    expect(
      {
        for (final item in store.read().requireValue)
          if (item.state == StoreItemState.installed) item.installId,
      },
      gateLocked,
      reason: 'store: a locked plugin offers no update',
    );
    expect(
      {for (final u in updates.read().requireValue.updates) u.row.installId},
      {
        for (final id in ids)
          if (!gateLocked.contains(id)) id,
      },
      reason: 'updates',
    );
    final byId = alerts.read().requireValue.byId;
    expect(
      {
        for (final id in ids)
          if (byId[id]?.contains(PluginAlert.proRequired) ?? false) id,
      },
      gateLocked,
      reason: 'alerts',
    );
    expect(byId[ids.first], contains(PluginAlert.packageMissing));

    final wired = w.container.read(pluginActionsProvider).gate;
    expect(await wired.lockedIds(), gateLocked, reason: 'the gate itself');
  });

  test('the startup scan reinstalls and downloads nothing', () async {
    // A link plugin (a public address, so its download would reach the
    // fetcher) whose folder is gone, and Pro, so nothing refuses the write.
    const id = 'plugin-0000000000000000000000000000000f';
    await w.install(
      id,
      source: const PluginSource.link('https://93.184.216.34/audius.zip'),
    );
    await w.loseFolder(id);
    final rows = w.container.read(pluginRowsProvider);
    Future<List<Object?>> facts() async => [
      for (final row in await rows.live())
        (row.installId, row.updatedAt, row.packageDir, row.packageSha256),
    ];
    final before = await facts();
    w.license.set(LicenseStatus.granted);
    await w.restart();

    final actions = w.container.read(pluginActionsProvider);
    await started();

    expect(actions.activity.snapshot.missing.keys, [id]);
    expect(w.fetcher.calls, isEmpty, reason: 'no download at startup');
    expect(await facts(), before, reason: 'no row written');
  });

  test(
    'a later scan that cannot read the disk keeps the known folder',
    () async {
      late _FlakyFiles flaky;
      final flakyWorld = SourceWorld(
        more: [
          pluginFilesProvider.overrideWith(
            (ref) => flaky = _FlakyFiles(ref.watch(appPathsProvider).dataDir),
          ),
        ],
      );
      addTearDown(flakyWorld.dispose);
      const id = 'plugin-0000000000000000000000000000000e';
      await flakyWorld.install(id);
      await flakyWorld.loseFolder(id);
      await flakyWorld.restart();
      await flakyWorld.container.read(pluginServicesProvider).queue.startup;
      final actions = flakyWorld.container.read(pluginActionsProvider);
      await pumpEventQueue(times: 200);
      expect(actions.activity.snapshot.missing.keys, [id]);

      flaky.failing = true;
      // As the store does when it opens.
      await actions.restorer.restoreMissing();

      expect(actions.activity.snapshot.missing.keys, [id]);
    },
  );

  group('the gate and the activity stay together', () {
    Future<Directory> folderOf(String id) async {
      final row = (await w.container.read(pluginRowsProvider).byId(id))!;
      return w.dir
          .listSync(recursive: true)
          .whereType<Directory>()
          .firstWhere(
            (d) => d.uri.pathSegments.reversed.skip(1).first == row.packageDir,
          );
    }

    test('a folder lost while the app runs, then back', () async {
      await installAll();
      await started();
      final actions = w.container.read(pluginActionsProvider);
      final gate = actions.gate;
      final whole = await plainGate().lockedIds();
      expect(await gate.lockedIds(), whole);
      expect(actions.activity.snapshot.missing, isEmpty);

      final before = await w.container.read(pluginRowsProvider).byId(ids[0]);
      final folder = await folderOf(ids[0]);
      final aside = Directory('${folder.path}.aside');
      await folder.rename(aside.path);
      final lost = await plainGate().lockedIds();
      expect(lost, contains(ids[0]));
      expect(lost, isNot(whole), reason: 'the lost folder changes the answer');
      expect(await gate.lockedIds(), lost, reason: 'the answer is the same');
      expect(actions.activity.snapshot.missing.keys, [ids[0]]);

      await aside.rename(folder.path);
      expect(await gate.lockedIds(), whole);
      expect(actions.activity.snapshot.missing, isEmpty);

      final after = await w.container.read(pluginRowsProvider).byId(ids[0]);
      expect(after!.updatedAt, before!.updatedAt, reason: 'no database write');
    });

    test('no change in the folders is no event', () async {
      await installAll();
      await w.loseFolder(ids.first);
      await w.restart();
      await started();
      final actions = w.container.read(pluginActionsProvider);
      var events = 0;
      final sub = actions.activity.watch().listen((_) => events++);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      final first = events;

      for (var i = 0; i < 3; i++) {
        await actions.gate.lockedIds();
        await actions.gate.streamingInstallAllowed(ids[1]);
      }
      await pumpEventQueue();
      expect(events, first, reason: 'the scan already knew this');
    });
  });
}
