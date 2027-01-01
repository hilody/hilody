import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables/plugin_tables.drift.dart';
import 'package:hilody/src/online/data/run/install_run_queue.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_store.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../database/support/test_db.dart';
import '../../lyrics/support/fake_plugin_runner.dart';
import '../../plugins/data/store_test_support.dart';
import '../tracks/tracks_test_support.dart';

void main() {
  late AppDatabase db;
  late PluginRows rows;
  late ProviderContainer container;

  Future<void> start() async {
    final live = await rows.live();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        pluginRowsProvider.overrideWithValue(rows),
        pluginConfigStoreProvider.overrideWithValue(
          PluginConfigStore(db, rows),
        ),
        pluginStorageStoreProvider.overrideWithValue(storageOf(db)),
        pluginRunnerProvider.overrideWithValue(FakePluginRunner()),
        installedPluginsProvider.overrideWith((ref) => Stream.value(live)),
      ],
    );
    addTearDown(container.dispose);
    // Lets the overridden stream deliver its rows.
    container.listen(installedPluginsProvider, (_, _) {});
    await pumpEventQueue();
  }

  setUp(() {
    db = openTestDb();
    rows = PluginRows(db);
  });
  tearDown(() => db.close());

  test('capabilities of a streaming plugin follow its script keys', () async {
    await installStreaming(
      rows,
      manifest: streamingWith(
        script: {
          'music.search': 'search.js',
          'music.stream': 'stream.js',
          'music.suggest': 'autocomplete.js',
          'music.home': 'home.js',
          'music.genre': 'genre.js',
          'music.album': 'album.js',
          'music.playlist': 'playlist.js',
          'music.artist': 'artist.js',
          'music.related': 'related.js',
          'music.link': 'resolve.js',
        },
      ),
    );
    await start();
    final caps = container.read(onlineCapabilitiesProvider(testInstallId()))!;
    expect([
      caps.autocomplete,
      caps.home,
      caps.genre,
      caps.album,
      caps.playlist,
      caps.artist,
      caps.related,
      caps.resolve,
    ], everyElement(isTrue));
  });

  test('a streaming plugin with only the required scripts', () async {
    await installStreaming(rows);
    await start();
    final caps = container.read(onlineCapabilitiesProvider(testInstallId()))!;
    expect(caps.autocomplete, isFalse);
    expect(caps.resolve, isFalse);
  });

  test('a lyrics plugin and an unknown id give null', () async {
    final id = testInstallId(2);
    await rows.installOrRevive(
      id,
      draftOf(packageOf()),
      const PluginSource.file('lyrics.zip'),
    );
    await start();
    expect(container.read(onlineCapabilitiesProvider(id)), isNull);
    expect(
      container.read(onlineCapabilitiesProvider(testInstallId(9))),
      isNull,
    );
  });

  test('the writer and the client build from the overridden parts', () async {
    await start();
    expect(container.read(onlineTrackWriterProvider), isA<OnlineTrackWriter>());
    expect(
      container.read(streamingRunClientProvider),
      isA<StreamingRunClient>(),
    );
  });

  test(
    'streamingRunClientProvider checks onlineStreamingLocksProvider on search',
    () async {
      final fakeRunner = FakePluginRunner();
      final c = ProviderContainer(
        overrides: [
          pluginRunnerProvider.overrideWithValue(fakeRunner),
          onlineStreamingLocksProvider.overrideWithValue(
            () async => {'locked-inst'},
          ),
        ],
      );
      addTearDown(c.dispose);
      final res = await c
          .read(streamingRunClientProvider)
          .search('locked-inst', 'q', aiOptions: null);
      expect((res as OnlineFailed).failure.kind, OnlineFailureKind.noScript);
      expect(fakeRunner.calls, isEmpty);
    },
  );

  test('one run queue serves every client', () async {
    await start();
    final queue = container.read(onlineRunQueueProvider);
    expect(queue, isA<InstallRunQueue>());
    expect(container.read(onlineRunQueueProvider), same(queue));
  });

  test('the manifest read tells loading, not streaming and scripts', () async {
    await installStreaming(rows);
    final lyrics = testInstallId(2);
    await rows.installOrRevive(
      lyrics,
      draftOf(packageOf()),
      const PluginSource.file('lyrics.zip'),
    );
    await start();
    final reads = Provider.autoDispose.family<ManifestScriptsRead, String>(
      readManifestScripts,
    );
    final scripts = container.read(reads(testInstallId()));
    expect(scripts, isA<ManifestScripts>());
    expect((scripts as ManifestScripts).keyToFile['music.search'], 'search.js');
    expect(container.read(reads(lyrics)), isA<ManifestScriptsNotStreaming>());
    expect(
      container.read(reads(testInstallId(9))),
      isA<ManifestScriptsNotStreaming>(),
    );
  });

  test(
    'capabilities follow the installs list through an error like before',
    () async {
      await installStreaming(rows);
      final live = await rows.live();
      final feed = StreamController<List<PluginRow>>();
      addTearDown(feed.close);
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          pluginRowsProvider.overrideWithValue(rows),
          pluginConfigStoreProvider.overrideWithValue(
            PluginConfigStore(db, rows),
          ),
          pluginRunnerProvider.overrideWithValue(FakePluginRunner()),
          installedPluginsProvider.overrideWith((ref) => feed.stream),
        ],
      );
      addTearDown(container.dispose);
      container.listen(installedPluginsProvider, (_, _) {});
      feed.add(live);
      await pumpEventQueue();
      expect(
        container.read(onlineCapabilitiesProvider(testInstallId())),
        isNotNull,
      );
      feed.addError(StateError('db'));
      await pumpEventQueue();
      expect(
        container.read(onlineCapabilitiesProvider(testInstallId())),
        isNull,
      );
    },
  );
}
