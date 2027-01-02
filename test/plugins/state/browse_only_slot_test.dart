import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/online/state/source/online_sources_provider.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/free_rule.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/state/alerts_provider.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody/src/plugins/state/store_items_provider.dart';
import 'package:hilody/src/plugins/state/streaming_slot_preference.dart';
import 'package:hilody/src/plugins/state/updates_provider.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';

import '../../support/async_settle.dart';
import '../data/install_test_support.dart';
import '../data/store_test_support.dart';
import '../domain/plugin_test_support.dart';
import '../fixtures/catalog_support.dart';
import '../fixtures/zip_builders.dart';
import 'remote_sources_support.dart';

const _url = 'https://repo.example.com/plugins.json';
const _viewOnly = {'music.search': 'search.js'};

void main() {
  group('Free with two playing sources and a view-only one', () {
    late SourceWorld w;
    tearDown(() => w.dispose());

    test('every place that locks sources locks the same ones', () async {
      w = SourceWorld();
      // Oldest first: the view-only source is older than the last two.
      final rows = <String, PluginRow>{};
      for (final slug in ['a', 'view', 'b', 'c']) {
        rows[slug] = await w.install(
          repoInstallId(_url, slug),
          source: PluginSource.repo(_url, slug),
          script: slug == 'view' ? _viewOnly : null,
        );
      }
      String id(String slug) => rows[slug]!.installId;
      final c = w.container;
      final catalog = okCatalog(
        catalogJson([
          for (final slug in rows.keys)
            entryJson({'slug': slug, 'type': 'streaming', 'version': 9}),
          entryJson({'slug': 'new-play', 'type': 'streaming'}),
          entryJson({
            'slug': 'new-view',
            'type': 'streaming',
            'features': ['browse-only'],
          }),
          entryJson({
            'slug': 'future',
            'type': 'streaming',
            'features': ['something-else'],
          }),
        ]),
        url: Uri.parse(_url),
      );
      await c
          .read(pluginRepoRowsProvider)
          .add(
            url: _url,
            name: 'Kho',
            catalogJson: encodeCatalog(catalog),
            addressKind: AddressKind.public,
            now: 1,
          );
      for (final p in [
        storeItemsProvider,
        updatesProvider,
        pluginAlertsProvider,
        onlineSourcesProvider,
        remoteSourcesProvider,
      ]) {
        addTearDown(c.listen(p, (_, _) {}).close);
      }
      // The view-only source was used last: it must hold no slot.
      await c.read(streamingSlotPreferenceNotifierProvider.notifier).set([
        id('view'),
      ]);
      await w.scan();
      await until(
        () =>
            c.read(updatesProvider).hasValue &&
            c.read(pluginAlertsProvider).hasValue &&
            c.read(storeItemsProvider).hasValue &&
            c.read(onlineSourcesProvider).hasValue &&
            c.read(remoteSourcesProvider).stateOf(w.songOf(rows['c']!)) ==
                TrackSourceState.locked,
        what: 'the lock to show',
      );

      expect(await c.read(pluginActionsProvider).gate.lockedIds(), {id('c')});
      final sources = c.read(remoteSourcesProvider);
      expect(
        [
          for (final slug in rows.keys)
            if (sources.stateOf(w.songOf(rows[slug]!)) ==
                TrackSourceState.locked)
              slug,
        ],
        ['c'],
      );
      final view = c.read(onlineSourcesProvider).requireValue;
      expect(view.lockedIds, {id('c')});
      expect(view.currentId, id('view'));
      final alerts = c.read(pluginAlertsProvider).requireValue;
      expect(
        [
          for (final slug in rows.keys)
            if (alerts.of(id(slug)).contains(PluginAlert.proRequired)) slug,
        ],
        ['c'],
      );
      expect(
        {
          for (final u in c.read(updatesProvider).requireValue.updates)
            u.row.installId,
        },
        {id('a'), id('view'), id('b')},
      );
      final states = {
        for (final item in c.read(storeItemsProvider).requireValue)
          item.entry.slug: item.state,
      };
      expect(states['view'], StoreItemState.updateAvailable);
      expect(states['b'], StoreItemState.updateAvailable);
      expect(states['c'], StoreItemState.installed);
      expect(states['new-play'], StoreItemState.locked);
      expect(states['new-view'], StoreItemState.notInstalled);
      expect(states['future'], StoreItemState.needsNewerApp);
    });

    test('a view-only package is not blocked and keeps no songs', () async {
      w = SourceWorld();
      final rows = [
        for (final (n, slug) in ['a', 'b', 'view'].indexed)
          await w.install(
            testInstallId(n + 1),
            source: PluginSource.repo(_url, slug),
            script: slug == 'view' ? _viewOnly : null,
          ),
      ];
      final view = rows.last;
      final ops = w.container.read(installOpsProvider);
      HeldPackage held(Map<String, Object?> manifest) => HeldPackage(
        token: 't',
        package: packageOf(manifest, {'src/stream.js': 'x'}),
        installId: testInstallId(4),
        source: const FileHeldSource('a.zip'),
        review: const InstallReview(),
        snapshot: null,
      );
      expect(await ops.freeSlotFull(held(streamingManifest())), FreeSlot.music);
      expect(
        await ops.freeSlotFull(held(streamingManifest(script: _viewOnly))),
        isNull,
      );
      expect((await ops.removePreview(view.installId))!.viewOnly, isTrue);
    });

    test('the SQL answer is the row answer for every stored text', () async {
      w = SourceWorld();
      final row = await w.install(testInstallId(1), script: _viewOnly);
      final rows = w.container.read(pluginRowsProvider);
      for (final (text, plays) in [
        (row.manifestJson, false),
        ('\uFEFF${row.manifestJson}', false),
        ('{"script":{"search":"s.js","stream":"t.js"}}', true),
        ('{"script":{"search":"s.js"}}', false),
        ('{"script":{"music.search":"s.js","music.stream":"t.js"}}', true),
        ('{"script":{"music.search":"s.js"}}', false),
        ('\uFEFF{"script":{"music.search":"s.js"}}', false),
        // No search script of either form: it counts.
        ('{"script":{}}', true),
        ('{"script":{"tab":"t.js"}}', true),
        ('{"script":["s.js"]}', true),
        // Unreadable or odd: still counted, as before.
        ('{}', true),
        ('{"script":"s.js"}', true),
        ('not json', true),
      ]) {
        await (w.db.update(w.db.plugins))
            .write(PluginsCompanion(manifestJson: Value(text)));
        final stored = (await rows.byId(row.installId))!;
        expect(stored.takesMusicSlot, plays, reason: text);
        expect(
          (await rows.watchStreaming().first).single.playsMusic,
          plays,
          reason: text,
        );
      }
    });
  });

  group('the gate', () {
    late InstallHarness h;
    tearDown(() => h.dispose());

    test(
      'a view-only source installs past the limit; an update that adds stream '
      'is gated like a new install',
      () async {
        h = InstallHarness();
        final playing = validZip(
          manifest: streamingManifest(),
          extra: {'src/stream.js': 'x'},
        );
        final repo = await h.addRepo({
          'a': {'type': 'streaming', 'version': 1},
          'b': {'type': 'streaming', 'version': 1},
        }, zip: playing);
        await h.installFromRepo(repo, 'a');
        await h.installFromRepo(repo, 'b');
        const viewUrl = 'https://view.example.com/plugins.json';
        Map<String, Map<String, Object?>> entry(int version) => {
          'view': {'type': 'streaming', 'version': version},
        };
        Map<String, Object?> manifest(int version, Map<String, String> s) {
          final json = streamingManifest(script: s);
          (json['metadata']! as Map<String, Object?>)['version'] = version;
          return json;
        }

        final viewRepo = await h.addRepo(
          entry(1),
          url: viewUrl,
          zip: validZip(manifest: manifest(1, _viewOnly)),
        );
        final view = await h.installFromRepo(
          viewRepo,
          'view',
          repoUrl: viewUrl,
        );
        expect(await h.actions.gate.lockedIds(), isEmpty);

        await h.setCatalog(viewRepo, entry(2), url: viewUrl);
        h.zips['https://cdn.example.com/view/plugin.zip'] = validZip(
          manifest: manifest(2, {
            'music.search': 'search.js',
            'music.stream': 'stream.js',
          }),
          extra: {'src/stream.js': 'x'},
        );
        final update = await h.actions.updater.update(view);
        expect(
          update,
          isA<InstallRefused>().having(
            (r) => r.failure,
            'failure',
            InstallFailure.proRequired,
          ),
        );
      },
    );

    test('an update cannot drop stream from a playing source, but it can '
        'replace an unreadable one', () async {
      h = InstallHarness();
      final repo = await h.addRepo(
        {
          'a': {'type': 'streaming', 'version': 1},
        },
        zip: validZip(
          manifest: streamingManifest(),
          extra: {'src/stream.js': 'x'},
        ),
      );
      final id = await h.installFromRepo(repo, 'a');
      final json = streamingManifest(script: _viewOnly);
      (json['metadata']! as Map<String, Object?>)['version'] = 2;
      await h.setCatalog(repo, {
        'a': {'type': 'streaming', 'version': 2},
      });
      h.zips['https://cdn.example.com/a/plugin.zip'] = validZip(manifest: json);

      expect(
        await h.actions.updater.update(id),
        isA<InstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.kindChange,
        ),
      );
      final kept = (await h.rows.byId(id))!;
      expect(kept.version, 1);
      expect(kept.takesMusicSlot, isTrue);

      await h.db
          .update(h.db.plugins)
          .write(
            // The parsed manifest is cached by `updatedAt`.
            PluginsCompanion(
              manifestJson: const Value('not json'),
              updatedAt: Value(kept.updatedAt + 1),
            ),
          );
      expect(await h.actions.updater.update(id), isA<Installed>());
      expect((await h.rows.byId(id))!.isViewOnly, isTrue);
    });
  });
}
