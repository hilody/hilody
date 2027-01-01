import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:hilody/src/playback/data/stream_proxy/playthrough.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/playback/state/stream_store_provider.dart';

import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
import '../stream_cache/store_harness.dart';
import '../stream_proxy/support/cache_harness.dart';
import '../support/controller_harness.dart';

class _Network implements NetworkCost {
  final events = StreamController<NetworkCostLevel>.broadcast();
  @override
  NetworkCostLevel current = NetworkCostLevel.unmetered;
  @override
  Stream<NetworkCostLevel> get changes => events.stream;
  @override
  Future<void> dispose() async {}
}

void main() {
  late Directory root;
  late MemorySettingsStore settings;
  late _OpenedStores opened;

  setUp(() async {
    opened = _OpenedStores();
    root = await Directory.systemTemp.createTemp('store');
    settings = MemorySettingsStore();
  });
  tearDown(() async {
    // A container closes its store without waiting, and closing still writes.
    for (final store in opened.stores) {
      await store.close();
    }
    await root.delete(recursive: true);
  });

  ProviderContainer container([List<Override> more = const []]) {
    final c = ProviderContainer(
      observers: [opened],
      overrides: [
        settingsStoreProvider.overrideWithValue(settings),
        appPathsProvider.overrideWithValue(TestAppPaths.under(root)),
        ...more,
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> setMb(int mb) =>
      writeSetting(settings, streamCacheMbSetting, mb);

  /// Waits for what a settings change asked of the store.
  Future<void> applied(StreamStore store) async {
    await pumpEventQueue();
    await store.settle();
  }

  Future<void> put(StreamStore store, String name, int length) async {
    final key = StreamKey(StreamRoute.cloud, 'source', name);
    final copy = (await store.create(key, info(length, name)))!;
    store.write(copy, 0, bytes(length));
    await store.closeCopy(copy);
  }

  test('one store opens under the cache folder, 1 GB by default', () async {
    final c = container();
    final store = c.read(streamStoreProvider);
    expect(identical(c.read(streamStoreProvider), store), isTrue);
    await store.ready;
    expect(store.enabled, isTrue);
    expect(store.root.path, '${root.path}/cache/stream');
    expect(store.capBytes, 1 << 30);
    c.dispose();
    expect(store.enabled, isFalse);
    await store.close();
  });

  test('the next song is fetched only when switched on, on a free network '
      'and with the cache on', () async {
    final network = _Network();
    final c = container([networkCostProvider.overrideWithValue(network)]);
    final store = c.read(streamStoreProvider);
    await store.ready;
    final filler = c.read(nextFillerProvider);
    expect(filler.allowed(), isTrue);

    for (final level in NetworkCostLevel.values) {
      network.current = level;
      expect(filler.allowed(), level == NetworkCostLevel.unmetered);
    }
    network.current = NetworkCostLevel.unmetered;

    await writeSetting(settings, preloadNextSetting, false);
    expect(filler.allowed(), isFalse);
    await writeSetting(settings, preloadNextSetting, true);
    expect(filler.allowed(), isTrue);

    await setMb(0);
    await applied(store);
    expect(filler.allowed(), isFalse);
  });

  for (final (name, stop) in <(String, Future<void> Function(_Network))>[
    (
      'the network turns metered',
      (network) async {
        network.current = NetworkCostLevel.metered;
        network.events.add(network.current);
      },
    ),
    (
      'it is switched off',
      (_) => writeSetting(settings, preloadNextSetting, false),
    ),
  ]) {
    test('a download ahead stops when $name', () {
      // The wait before a download is skipped: nothing here waits for time.
      const wait = Duration(seconds: 2);
      return runZoned(
        () async {
          final network = _Network();
          final c = container([networkCostProvider.overrideWithValue(network)]);
          final store = c.read(streamStoreProvider);
          await store.ready;
          final filler = c.read(nextFillerProvider);
          expect(filler.settle, wait);

          final data = patternedMp3(64 << 10);
          final hub = CacheHub(RangeServer(data), cacheLimits);
          final gate = Completer<void>();
          final background = RangeServer(data)..hold = gate.future;
          final next = cachePlaythrough(store, hub, background: background);
          await openFrom(store, hub, next);
          next.opened.complete(const OpenDone());
          next.refs = 1;
          filler.watch(next);
          while (background.asked.isEmpty) {
            await pumpEventQueue();
          }

          await stop(network);
          await pumpEventQueue();
          gate.complete();
          await pumpEventQueue();
          expect(background.cancelled, isTrue);
          next.end();
          c.dispose();
          await store.close();
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) =>
              parent.createTimer(
                zone,
                duration == wait ? Duration.zero : duration,
                callback,
              ),
        ),
      );
    });
  }

  test('a stored limit that is not on offer reads as the default', () {
    for (final odd in [-1, 700, 1 << 40, 512.5, '512', true, null]) {
      final store = MemorySettingsStore();
      unawaited(store.write(streamCacheMbSetting.key, odd));
      expect(readSetting(store, streamCacheMbSetting), 1024, reason: '$odd');
    }
    for (final mb in streamCacheSizesMb) {
      final store = MemorySettingsStore();
      unawaited(store.write(streamCacheMbSetting.key, mb));
      expect(readSetting(store, streamCacheMbSetting), mb);
    }
  });

  test('a new limit goes into the same store: lower, off, on again', () async {
    final c = container();
    final store = c.read(streamStoreProvider);
    await store.ready;
    await put(store, 'a', 1000);

    await setMb(512);
    await applied(store);
    expect(store.capBytes, 512 << 20);
    expect(store.totalBytes, 1000);

    // The song that is playing is held, and goes too.
    store.hold(StreamKey(StreamRoute.cloud, 'source', 'a'));
    await setMb(0);
    await applied(store);
    expect(store.capBytes, 0);
    expect(await files(store.root), isEmpty);
    final key = StreamKey(StreamRoute.cloud, 'source', 'b');
    expect(await store.create(key, info()), isNull);

    await setMb(2048);
    await applied(store);
    await put(store, 'b', 100);
    expect(store.totalBytes, 100);
    expect(identical(c.read(streamStoreProvider), store), isTrue);
  });

  test(
    'started while off, leftovers go and the store can be turned on',
    () async {
      final first = await openStore(Directory('${root.path}/cache/stream'));
      await put(first, 'a', 1000);
      await first.close();

      await setMb(0);
      final store = container().read(streamStoreProvider);
      await store.ready;
      await store.settle();
      expect(await files(store.root), isEmpty);

      await setMb(1024);
      await applied(store);
      await put(store, 'b', 100);
      expect(store.totalBytes, 100);
    },
  );

  test(
    'a window without the folder still measures, and deletes nothing',
    () async {
      final owner = await openStore(Directory('${root.path}/cache/stream'));
      await put(owner, 'a', 1000);
      // Ten bytes far into a song: its file is mostly a hole.
      final sparse = (await owner.create(
        StreamKey(StreamRoute.cloud, 'source', 'b'),
        info(1 << 20, 'b'),
      ))!;
      owner.write(sparse, 900000, bytes(10));
      await owner.closeCopy(sparse);

      final storage = container().read(streamCacheStorageProvider);
      await storage.ready;
      expect(storage.locked, isTrue);
      expect(await storage.sizeBytes(), 1010);
      await expectLater(storage.clear(), throwsStateError);
      await setMb(0);
      await pumpEventQueue();
      expect(owner.totalBytes, 1010);
      expect(await storage.sizeBytes(), 1010);
    },
  );

  test('the size follows a folder the system cleared', () async {
    final c = container();
    final storage = c.read(streamCacheStorageProvider);
    final store = c.read(streamStoreProvider);
    await storage.ready;
    await put(store, 'a', 1000);
    expect(await storage.sizeBytes(), 1000);

    await store.root.delete(recursive: true);
    expect(await storage.sizeBytes(), 0);
    expect(storage.locked, isFalse);
  });

  test('what a clear could not delete stays counted until a retry', () async {
    final c = container();
    final storage = c.read(streamCacheStorageProvider);
    final store = c.read(streamStoreProvider);
    await storage.ready;
    await put(store, 'a', 1000);
    final group = (await files(store.root)).first.split('/').first;
    final folder = '${store.root.path}/$group';
    Future<void> chmod(String mode) async {
      expect((await Process.run('chmod', [mode, folder])).exitCode, 0);
    }

    await chmod('555');
    addTearDown(() async {
      if (await Directory(folder).exists()) await chmod('755');
    });
    await expectLater(storage.clear(), throwsStateError);
    expect(store.totalBytes, 0);
    expect(await storage.sizeBytes(), 1000);

    await chmod('755');
    await storage.clear();
    expect(await storage.sizeBytes(), 0);
    // The song can be stored again without a restart.
    await put(store, 'a', 1000);
    expect(await storage.sizeBytes(), 1000);
  });

  test('a lower limit counts held songs only when the rest is short', () async {
    final store = await openStore(Directory('${root.path}/own'));
    for (final name in ['a', 'b', 'c']) {
      await put(store, name, 1000);
    }
    expect(await store.wouldDrop(3000), 0);
    // Down to nine tenths of the limit, in whole songs.
    expect(await store.wouldDrop(2000), 2000);
    for (final name in ['a', 'b']) {
      store.hold(StreamKey(StreamRoute.cloud, 'source', name));
    }
    expect(await store.wouldDrop(2000), 1000);
    // The other song is not enough: a held one goes after its release.
    expect(await store.wouldDrop(1500), 2000);
    await store.setCap(2000);
    await store.settle();
    expect(store.totalBytes, 2000);
  });

  test('a disk short of space is told', () async {
    final store = StreamStore(
      Directory('${root.path}/own'),
      freeSpace: (_) async => 0,
    );
    addTearDown(store.close);
    // Asked before the first look at the disk is over: it waits for it.
    expect(await store.keepsReserve(), isTrue);
    expect(store.outOfSpace, isTrue);
  });

  test('a disk that cannot say keeps no reserve', () async {
    final store = StreamStore(
      Directory('${root.path}/own'),
      freeSpace: (_) async => null,
    );
    addTearDown(store.close);
    expect(await store.keepsReserve(), isFalse);
  });

  test('played songs go first, then the farthest ahead, the current last', () {
    const uids = ['a', 'b', null, 'd', 'e'];
    expect(streamEvictionOrder(uids, 1), ['a', 'e', 'd', 'b']);
    expect(streamEvictionOrder(uids, null), ['e', 'd', 'b', 'a']);
    expect(streamEvictionOrder(const [], null), isEmpty);
  });

  test('the store asks the queue of the player once there is one', () async {
    final h = await Harness.create(tracks: 4);
    addTearDown(h.close);
    await h.play(start: 1);
    await h.settle();
    final rows = await h.db.select(h.db.tracks).get();
    final uid = {for (final row in rows) row.id: row.uid};

    Future<List<String>> ask({required bool created}) async {
      final c = container([
        appDatabaseProvider.overrideWithValue(h.db),
        playerControllerProvider.overrideWithValue(h.c),
        playerCreatedProvider.overrideWithValue(created),
      ]);
      final store = c.read(streamStoreProvider);
      final order = await store.queueOrder!();
      c.dispose();
      await store.close();
      return order;
    }

    expect(await ask(created: false), isEmpty);
    expect(await ask(created: true), [
      for (final i in [0, 3, 2, 1]) uid[h.tracks[i].value],
    ]);
  });
}

final class _OpenedStores extends ProviderObserver {
  final stores = <StreamStore>[];

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) {
    if (value is StreamStore) stores.add(value);
  }
}
