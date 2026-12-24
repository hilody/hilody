import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/media/domain/remote_covers.dart';
import 'package:hilody/src/online/data/cache/cover_names.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';

import '../../plugins/data/store_test_support.dart';
import '../../plugins/domain/plugin_test_support.dart';
import '../proxy/support/world_rows.dart';
import 'cover_cache_support.dart';

void main() {
  final rig = CoverCacheRig()..install();

  Future<PluginRow> installKind(
    String kind, {
    PluginSource source = const PluginSource.repo(
      'https://repo.example.com/plugins.json',
      'meta',
    ),
    List<String> consented = worldHosts,
  }) => rig.rows.transaction(() async {
    final json = kind == 'lyrics' ? validManifest() : metadataManifest();
    final package = packageOf(json, {
      for (final f in (json['script']! as Map).values)
        'src/$f': 'function execute(i) { return i; }',
    });
    final (_, row) = await rig.rows.installOrRevive(
      testInstallId(7),
      draftOf(package),
      source,
    );
    await (rig.db.update(
      rig.db.plugins,
    )..where((t) => t.installId.equals(row.installId))).write(
      PluginsCompanion(consentedHostsJson: Value(jsonEncode(consented))),
    );
    return (await rig.rows.byId(row.installId))!;
  });

  RemoteCoverRef refOf(PluginRow row, {String host = 'stream.example.test'}) =>
      RemoteCoverRef(
        installId: row.installId,
        kind: RemoteCoverKind.track,
        itemId: 's1',
        url: 'https://$host/c.jpg',
      );

  String groupOf(PluginRow row) =>
      coverGroupName(row.installId, pluginSourceAccount(row));

  void serve() => rig.up.put('/c.jpg', jpegBytes());

  test('a metadata plugin cover is downloaded into its own folder', () async {
    serve();
    final row = await installKind('metadata');
    final cache = rig.start();
    final result = await rig.fetch(refOf(row));
    expect(result, isA<RemoteCoverFiles>());
    expect(rig.onDisk()[groupOf(row)], hasLength(2));
    expect(cache.groupOf(row.installId), groupOf(row));
  });

  test('an undeclared host is not asked', () async {
    serve();
    final row = await installKind('metadata');
    rig.start();
    final result = await rig.fetch(refOf(row, host: 'other.example.test'));
    expect(result, isA<RemoteCoverNone>());
    expect(rig.importer.calls, 0);
    expect(rig.up.requests, isEmpty);
    // The same cache does serve the declared host.
    expect(await rig.fetch(refOf(row)), isA<RemoteCoverFiles>());
  });

  test('a host that was not agreed to is not asked', () async {
    serve();
    final row = await installKind('metadata', consented: const []);
    final cache = rig.start();
    expect(await rig.fetch(refOf(row)), isA<RemoteCoverNone>());
    expect(rig.up.requests, isEmpty);
    // The plugin is served: only the consent is missing.
    expect(cache.groupOf(row.installId), groupOf(row));
  });

  test('removing it deletes the folder; installing again downloads', () async {
    serve();
    const source = PluginSource.file('m.zip');
    final row = await installKind('metadata', source: source);
    final cache = rig.start();
    await rig.fetch(refOf(row));
    expect(rig.onDisk(), contains(groupOf(row)));

    final purged = cache.changes.firstWhere((c) => c is CoverPurged);
    await rig.rows.remove(row.installId);
    await purged;
    await cache.whenIdle();
    expect(rig.onDisk(), isNot(contains(groupOf(row))));

    final again = await installKind('metadata', source: source);
    expect(groupOf(again), isNot(groupOf(row)));
    await pumpEventQueue();
    expect(await rig.fetch(refOf(again)), isA<RemoteCoverFiles>());
  });

  // Installing from the repo again revives the row, so the folder name stays.
  test(
    'removing and installing from the repo again reopens the folder',
    () async {
      serve();
      final row = await installKind('metadata');
      final cache = rig.start();
      await rig.fetch(refOf(row));

      final purged = cache.changes.firstWhere((c) => c is CoverPurged);
      await rig.rows.remove(row.installId);
      await purged;
      await cache.whenIdle();

      final again = await installKind('metadata');
      expect(groupOf(again), groupOf(row));
      await pumpEventQueue();
      await cache.whenIdle();
      expect(await rig.fetch(refOf(again)), isA<RemoteCoverFiles>());
    },
  );

  test('a restart keeps the covers of an installed plugin', () async {
    serve();
    final row = await installKind('metadata');
    var cache = rig.start();
    await rig.fetch(refOf(row));
    await cache.close();

    cache = rig.start();
    await cache.whenIdle();
    expect(rig.onDisk()[groupOf(row)], hasLength(2));
    expect(await rig.fetch(refOf(row)), isA<RemoteCoverFiles>());
    expect(rig.importer.calls, 1);
  });

  test('a lyrics plugin has no covers', () async {
    serve();
    final row = await installKind('lyrics');
    final cache = rig.start();
    expect(await rig.fetch(refOf(row)), isA<RemoteCoverNone>());
    expect(cache.groupOf(row.installId), '');
    expect(rig.up.requests, isEmpty);
    expect(rig.onDisk(), isEmpty);
  });
}
