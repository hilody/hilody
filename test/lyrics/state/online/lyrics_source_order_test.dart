import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/lyrics/data/online/online_cache_store.dart';
import 'package:hilody/src/lyrics/domain/online/source_order.dart';
import 'package:hilody/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../../database/support/test_db.dart';
import '../../../plugins/data/store_test_support.dart';
import '../../../plugins/domain/plugin_test_support.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_app_paths.dart';

class _Store extends OnlineCacheStore {
  _Store(super.db);

  int reads = 0;
  bool fail = false;
  Completer<void>? gate;

  @override
  Future<Map<String, SourceHistory>> historyByProvider() async {
    reads++;
    // An exception as a database gives, which a provider would retry.
    if (fail) throw const FileSystemException('db');
    await gate?.future;
    return super.historyByProvider();
  }
}

void main() {
  late AppDatabase db;
  late _Store store;
  late ProviderContainer container;

  setUp(() {
    db = openTestDb();
    store = _Store(db);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        onlineCacheStoreProvider.overrideWithValue(store),
        appPathsProvider.overrideWithValue(
          TestAppPaths.single(Directory.systemTemp),
        ),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> install(int n) => container
      .read(pluginRowsProvider)
      .installOrRevive(
        testInstallId(n),
        draftOf(packageOf(validManifest(), const {})),
        const PluginSource.file('demo.zip'),
      );

  Future<void> synced(int n, String key) => store.putFound(
    key,
    testInstallId(n),
    remoteId: 'r',
    syncedText: '[00:01.00] words',
    remoteDurationMs: 200000,
    now: 0,
  );

  Future<void> listen() async {
    container.listen(lyricsSourceListProvider, (_, _) {});
    container.listen(lyricsSourcesLoadedProvider, (_, _) {});
    await pumpEventQueue(times: 50);
  }

  List<String> ids() => [
    for (final s in container.read(lyricsSourcesProvider)) s.id,
  ];

  test('the cache counts results and misses, however old', () async {
    await synced(1, 'a');
    await store.putFound(
      'b',
      testInstallId(1),
      remoteId: 'r',
      plainText: 'w',
      now: 0,
    );
    await store.putFound(
      'c',
      testInstallId(1),
      remoteId: 'r',
      syncedText: '[00:01.00] words',
      now: 0,
    );
    await store.putNotFound('d', testInstallId(1), now: 0);
    expect(await store.historyByProvider(), {
      testInstallId(1): (answered: 4, synced: 2, timed: 1),
    });
  });

  test('only the newest rows count', () async {
    await synced(2, 'old');
    for (var i = 0; i < OnlineCacheStore.historyRows; i++) {
      await store.putNotFound('k$i', testInstallId(1), now: 0);
    }
    expect(await store.historyByProvider(), {
      testInstallId(1): (
        answered: OnlineCacheStore.historyRows,
        synced: 0,
        timed: 0,
      ),
    });
  });

  test('lyrics saved, a pause and a touched row change nothing: no new order, '
      'no restart of the lookups', () async {
    await install(1);
    await install(2);
    await synced(1, 'a');
    await synced(2, 'a');
    await store.putNotFound('b', testInstallId(2), now: 0);
    await listen();
    expect(ids(), [testInstallId(1), testInstallId(2)]);

    var changes = 0;
    var loaded = 0;
    // By value, as the lookups do before they restart.
    container.listen(lyricsSourceListProvider, (previous, next) {
      if (!listEquals(previous, next)) changes++;
    });
    container.listen(lyricsSourcesLoadedProvider, (_, _) => loaded++);
    for (var i = 0; i < 5; i++) {
      await synced(2, 'new$i');
    }
    await db.customStatement("UPDATE plugins SET name = name || ''");
    db.markTablesUpdated({db.plugins, db.onlineLyrics});
    await pumpEventQueue(times: 50);
    expect((changes, loaded, store.reads), (0, 0, 1));
    expect(ids(), [testInstallId(1), testInstallId(2)]);

    container
        .read(pluginPausesProvider)
        .pause(testInstallId(1), const Duration(minutes: 1));
    await pumpEventQueue(times: 50);
    expect((loaded, store.reads), (0, 1));
    expect(ids(), [testInstallId(1), testInstallId(2)]);
  });

  test('an install and an uninstall count again', () async {
    await install(1);
    await install(2);
    await synced(2, 'a');
    await store.putNotFound('a', testInstallId(1), now: 0);
    await listen();
    expect(ids(), [testInstallId(2), testInstallId(1)]);

    for (var i = 0; i < 5; i++) {
      await synced(1, 'new$i');
    }
    await install(3);
    await pumpEventQueue(times: 50);
    expect(store.reads, 2);
    expect(ids(), [testInstallId(3), testInstallId(1), testInstallId(2)]);
    expect(container.read(lyricsSourcesLoadedProvider), isTrue);

    await container.read(pluginRowsProvider).remove(testInstallId(3));
    await pumpEventQueue(times: 50);
    expect(store.reads, 3);
    expect(ids(), [testInstallId(1), testInstallId(2)]);
  });

  test('not loaded until the order is known', () async {
    await install(1);
    await install(2);
    await synced(2, 'a');
    await store.putNotFound('a', testInstallId(1), now: 0);
    final gate = store.gate = Completer();
    await listen();
    expect(container.read(lyricsSourcesLoadedProvider), isFalse);
    gate.complete();
    await pumpEventQueue(times: 50);
    expect(container.read(lyricsSourcesLoadedProvider), isTrue);
    expect(ids(), [testInstallId(2), testInstallId(1)]);
  });

  test('counting again keeps loaded and the old order', () async {
    await install(1);
    await install(2);
    await install(3);
    await synced(2, 'a');
    await store.putNotFound('a', testInstallId(1), now: 0);
    await listen();
    final unloaded = <bool>[];
    container.listen(lyricsSourcesLoadedProvider, (_, next) {
      if (!next) unloaded.add(next);
    });

    final gate = store.gate = Completer();
    await container.read(pluginRowsProvider).remove(testInstallId(3));
    await pumpEventQueue(times: 50);
    expect(store.reads, 2);
    expect(unloaded, isEmpty);
    expect(ids(), [testInstallId(2), testInstallId(1)]);

    // A new plugin still waits for its configuration, not for the count.
    await install(3);
    await pumpEventQueue(times: 50);
    expect(container.read(lyricsSourcesLoadedProvider), isTrue);
    expect(ids(), [testInstallId(3), testInstallId(2), testInstallId(1)]);
    gate.complete();
  });

  test('a failed read leaves the install order, loaded', () async {
    await install(1);
    await install(2);
    await synced(2, 'a');
    store.fail = true;
    await listen();
    expect(container.read(lyricsSourcesLoadedProvider), isTrue);
    expect(ids(), [testInstallId(1), testInstallId(2)]);
  });
}
