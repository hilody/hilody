import 'dart:io';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor, Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_entry_file.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/state/stream_store_provider.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
import '../stream_cache/store_harness.dart';

/// The reads of the track table, which is what a row lookup costs.
class _TrackReads extends QueryInterceptor {
  var count = 0;
  var failing = false;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (statement.contains('"tracks"')) {
      count++;
      if (failing) throw StateError('disk');
    }
    return super.runSelect(executor, statement, args);
  }
}

void main() {
  late Directory root;
  late MemorySettingsStore settings;
  late AppDatabase db;
  late _TrackReads reads;
  late ProviderContainer c;
  late StreamStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cached-ids');
    settings = MemorySettingsStore();
    reads = _TrackReads();
    db = AppDatabase(
      NativeDatabase.memory(setup: configureConnection).interceptWith(reads),
    );
    c = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(settings),
        appPathsProvider.overrideWithValue(TestAppPaths.under(root)),
        appDatabaseProvider.overrideWithValue(db),
        extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
      ],
    );
    store = c.read(streamStoreProvider);
    await store.ready;
  });
  tearDown(() async {
    c.dispose();
    await store.close();
    await db.close();
    await root.delete(recursive: true);
  });

  /// Listens as a row does, and waits for the first answer.
  Future<ProviderSubscription<AsyncValue<Set<int>>>> watch() async {
    final sub = c.listen(cachedTrackIdsProvider, (_, _) {});
    await until(() => sub.read().hasValue);
    return sub;
  }

  /// A source and one track of it, with `size` / `revision` as scanned.
  Future<({int id, String uid, String trackUid})> track(
    String locator, {
    String kind = SourceKind.webdav,
    String status = TrackStatus.remote,
    String? scanError,
    int? size,
    String? revision,
    String? install,
  }) async {
    final uid = 'uid-$locator';
    final source = await addSource(db, kind: kind, uid: uid, root: install);
    final id = await addTrack(
      db,
      source,
      locator: locator,
      status: status,
      uid: 'track-$locator',
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      TracksCompanion(
        sizeBytes: Value(size),
        revision: Value(revision),
        scanError: Value(scanError),
      ),
    );
    return (id: id, uid: uid, trackUid: 'track-$locator');
  }

  Future<void> put(
    String locator, {
    StreamRoute route = StreamRoute.cloud,
    int stored = 100,
    String? revision,
    String? config,
  }) async {
    final key = StreamKey(route, 'uid-$locator', locator);
    final copy = (await store.create(
      key,
      StreamEntryInfo(
        trackUid: 'track-$locator',
        total: 100,
        format: 'mp3',
        revision: revision,
        configSignature: config,
      ),
    ))!;
    store.write(copy, 0, bytes(stored));
    await store.closeCopy(copy);
  }

  /// Lets every queued refresh run.
  Future<void> idle() async {
    await store.settle();
    await pumpEventQueue();
  }

  test('one query per change of the stored songs, among 10,000', () async {
    final source = await addSource(db, kind: SourceKind.webdav, uid: 'big');
    await db.batch((batch) {
      batch.insertAll(db.tracks, [
        for (var i = 0; i < 10000; i++)
          TracksCompanion.insert(
            uid: 'big-$i',
            sourceId: source,
            locator: '$i',
            relPath: '$i',
            title: 'Shape of You',
            status: const Value(TrackStatus.remote),
            addedAt: 1,
            updatedAt: 1,
          ),
      ]);
    });
    final a = await track('a');
    final b = await track('b');
    final sub = await watch();
    expect(sub.read().value, isEmpty);
    reads.count = 0;

    await put('a');
    await until(() => sub.read().value!.contains(a.id));
    expect(reads.count, 1);

    // Pieces of a song being stored change the store, not the whole songs.
    final copy = (await store.create(
      StreamKey(StreamRoute.cloud, 'uid-b', 'b'),
      StreamEntryInfo(trackUid: b.trackUid, total: 100, format: 'mp3'),
    ))!;
    for (var at = 0; at < 90; at += 10) {
      store.write(copy, at, bytes(10, at));
      await store.commit(copy);
    }
    await idle();
    expect(reads.count, 1);
    expect(sub.read().value, {a.id});

    store.write(copy, 90, bytes(10, 90));
    await store.closeCopy(copy);
    await until(() => sub.read().value!.contains(b.id));
    expect(reads.count, 2);
  });

  test('a limit of zero asks nothing, even of a copy still held', () async {
    await track('a');
    await put('a');
    final key = StreamKey(StreamRoute.cloud, 'uid-a', 'a');
    // The song being played keeps its copy when the limit drops to zero.
    store.hold(key);
    addTearDown(() => store.release(key));
    await writeSetting(settings, streamCacheMbSetting, 0);
    await idle();
    expect(store.capBytes, 0);
    expect(store.lookup(key)?.complete, isTrue);
    reads.count = 0;
    final sub = await watch();
    await idle();
    expect(sub.read().value, isEmpty);
    expect(reads.count, 0);
  });

  test('only a copy the open would take counts', () async {
    final good = await track('good', size: 100, revision: 'r1');
    await track('gone', scanError: 'cloud_gone');
    await track('missing', status: TrackStatus.missing);
    await track('resized', size: 101);
    await track('edited', revision: 'r2');
    await track('half');
    await track('moved');
    for (final name in ['good', 'gone', 'missing', 'resized']) {
      await put(name, revision: name == 'good' ? 'r1' : null);
    }
    await put('edited', revision: 'r1');
    await put('half', stored: 99);
    await put('moved');
    await db.customStatement(
      "UPDATE tracks SET locator = 'elsewhere' WHERE uid = 'track-moved'",
    );
    final sub = await watch();
    await until(() => sub.read().value!.isNotEmpty);
    expect(sub.read().value, {good.id});
    expect(await readTrackCached(c, [good.id]), isTrue);
    expect(await readTrackCached(c, [good.id + 1]), isFalse);
  });

  test('a rescanned file is asked about again', () async {
    final a = await track('a', size: 100);
    await put('a');
    final sub = await watch();
    await until(() => sub.read().value!.contains(a.id));

    await (db.update(db.tracks)..where((t) => t.id.equals(a.id))).write(
      const TracksCompanion(sizeBytes: Value(101)),
    );

    await until(() => sub.read().value!.isEmpty);
  });

  test('a failed read leaves the rows as they were', () async {
    final a = await track('a');
    await track('b');
    await put('a');
    final sub = await watch();
    await until(() => sub.read().value!.contains(a.id));

    reads
      ..count = 0
      ..failing = true;
    await put('b');
    await until(() => reads.count > 0);
    await idle();

    expect(sub.read().value, {a.id});
  });

  test('a plugin copy counts only under the config of today', () async {
    final a = await track('a', kind: SourceKind.plugin, install: 'inst');
    await put(
      'a',
      route: StreamRoute.plugin,
      config: streamConfigSignature({'quality': 'low'}),
    );
    final b = await track('b', kind: SourceKind.plugin, install: 'inst');
    await put(
      'b',
      route: StreamRoute.plugin,
      config: streamConfigSignature(const {}),
    );
    final sub = await watch();
    await until(() => sub.read().value!.isNotEmpty);
    expect(sub.read().value, {b.id});
    expect(sub.read().value, isNot(contains(a.id)));

    // The user goes back to the setting the first song was stored under. The
    // plugin row the settings belong to is not what this is about.
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customInsert(
      'INSERT INTO plugin_data (install_id, config_json) '
      "VALUES ('inst', '{\"quality\":\"low\"}')",
      updates: {db.pluginData},
    );
    await until(() => sub.read().value!.contains(a.id));
    expect(sub.read().value, {a.id});
  });
}
