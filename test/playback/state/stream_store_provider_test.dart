import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/playback/state/stream_store_provider.dart';

import '../../support/test_app_paths.dart';
import '../support/controller_harness.dart';

void main() {
  late Directory root;

  setUp(() async => root = await Directory.systemTemp.createTemp('store'));
  tearDown(() => root.delete(recursive: true));

  ProviderContainer container(int cap, [List<Override> more = const []]) {
    final c = ProviderContainer(
      overrides: [
        streamStoreCapProvider.overrideWithValue(cap),
        appPathsProvider.overrideWithValue(TestAppPaths.under(root)),
        ...more,
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('a cap of zero makes no store and no folder', () {
    expect(container(0).read(streamStoreProvider), isNull);
    expect(Directory('${root.path}/cache/stream').existsSync(), isFalse);
  });

  test('a cap opens one store under the cache folder and closes it', () async {
    final c = container(1 << 20);
    final store = c.read(streamStoreProvider)!;
    expect(identical(c.read(streamStoreProvider), store), isTrue);
    await store.ready;
    expect(store.enabled, isTrue);
    expect(store.root.path, '${root.path}/cache/stream');
    expect(store.capBytes, 1 << 20);
    c.dispose();
    expect(store.enabled, isFalse);
    await store.close();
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
      final c = container(1 << 20, [
        appDatabaseProvider.overrideWithValue(h.db),
        playerControllerProvider.overrideWithValue(h.c),
        playerCreatedProvider.overrideWithValue(created),
      ]);
      final store = c.read(streamStoreProvider)!;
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
