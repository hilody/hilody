import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart'
    show
        cloudRemotePlaybackOverride,
        cloudSongRefreshOverride,
        remotePlaybackOverride;
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/library/state/scan/read_rules_settings.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/data/stream_proxy/upstream_opener.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart'
    show CancelToken, CloudSongItem, CloudSongTags;
import 'package:hilody_source_api/net.dart';

import '../../database/support/test_db.dart';
import '../../playback/support/opened_stores.dart';
import '../../support/async_settle.dart';
import '../../support/fake_cloud_source.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';

class _License implements LicenseService {
  var status = LicenseStatus.granted;
  final controller = StreamController<void>.broadcast(sync: true);
  @override
  LicenseStatus statusOf(ProFeature feature) => status;
  @override
  Stream<void> get changes => controller.stream;

  void set(LicenseStatus value) {
    status = value;
    controller.add(null);
  }
}

/// The app container under a [ProviderScope], with one account of a source
/// that needs Pro: an unused provider is disposed in a microtask here.
class _App {
  _App(this.db, this.server, this.license, this.container, this.sourceId);
  final AppDatabase db;
  final FakeCloudServer server;
  final _License license;
  final ProviderContainer container;
  final int sourceId;

  Future<Playable> resolve(int id) async => (await container
      .read(playableResolverProvider)
      .resolve([TrackId(id)]))[TrackId(id)]!;

  Future<int> song(String locator, {String? scanError}) async {
    final id = await addTrack(
      db,
      sourceId,
      locator: locator,
      status: TrackStatus.remote,
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      TracksCompanion(scanError: Value(scanError)),
    );
    return id;
  }
}

Future<int> _account(AppDatabase db, String uid, String kind) async {
  final id = await db
      .into(db.sources)
      .insert(
        SourcesCompanion.insert(
          uid: uid,
          kind: kind,
          name: uid,
          account: const Value('fake-77'),
          root: const Value(''),
          configJson: const Value('{"auth":{"token":"token-code-1"}}'),
          addedAt: 0,
          updatedAt: 0,
        ),
      );
  await db
      .into(db.sourceMounts)
      .insert(SourceMountsCompanion.insert(sourceId: Value(id), addedAt: 0));
  return id;
}

void _scoped(String name, Future<void> Function(_App app) body) {
  testWidgets(name, (tester) async {
    // Widget tests answer every request with 400.
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    await tester.runAsync(() async {
      final server = FakeCloudServer();
      final license = _License();
      final dir = await Directory.systemTemp.createTemp('blocked-');
      final opened = OpenedStores();
      addTearDown(() async {
        await opened.close();
        await dir.delete(recursive: true);
      });
      final db = openTestDb();
      final limiter = HostLimiter();
      final container = ProviderContainer(
        retry: (_, _) => null,
        observers: [opened],
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appPathsProvider.overrideWithValue(TestAppPaths.single(dir)),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..addCloudSource(
              fakeCloudEntry(server, requiredFeature: const ProFeature('pro')),
            ),
          ),
          licenseServiceProvider.overrideWithValue(license),
          currentReadRulesProvider.overrideWithValue(LibraryReadRules.defaults),
          cloudRemotePlaybackOverride,
          cloudSongRefreshOverride,
          remotePlaybackOverride,
          cloudServicesOverride(
            limiter: limiter,
            metered: () => false,
            decode: (path, _) async => TagRead(path: path),
            saveCover: (_) async => 'cover',
          ),
        ],
      );
      final id = await _account(db, 'uid', 'fake-cloud');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SizedBox(),
        ),
      );
      await container.read(cloudAccountSessionsProvider).ready;
      await body(_App(db, server, license, container, id));
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await license.controller.close();
      await limiter.dispose();
      await db.close();
    });
  });
}

/// An Ogg file as far as the format check reads.
final _ogg = [...'OggS'.codeUnits, ...List.filled(4096, 0)];

void main() {
  _scoped('a song that plays reads to its end after a lock', (app) async {
    app.server.files['s1'] = _ogg;
    final id = await app.song('s1');
    final uri = (await app.resolve(id) as RemoteStream).uri;
    final cloud = app.container.read(cloudPlaybackProvider);
    expect(
      await cloud.openOptionsFor(uri, abandoned: Completer<void>().future),
      isNotNull,
    );

    app.license.set(LicenseStatus.locked);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final response = await (await client.getUrl(uri)).close();
    expect(
      await response.fold<List<int>>([], (all, part) => all..addAll(part)),
      _ogg,
    );
    final connection = cloud.connectionFor(cloud.lookup('$uri')!)!;
    final chunk = await connection.opener.open(
      connection.target,
      100,
      199,
      cancel: CancelToken(),
      deadline: const Duration(seconds: 5),
    );
    final open = chunk.fold((c) => c, (failure) => null) as ChunkOpen;
    await open.handle.close();
  });

  _scoped('a lost song of any refreshing source is marked', (app) async {
    final id = await app.song('lost');
    await app.db.customStatement('UPDATE tracks SET in_library = 1');
    final uri = (await app.resolve(id) as RemoteStream).uri;
    expect(
      await app.container
          .read(cloudPlaybackProvider)
          .openOptionsFor(uri, abandoned: Completer<void>().future),
      isNull,
    );
    final row = await (app.db.select(
      app.db.tracks,
    )..where((t) => t.id.equals(id))).getSingle();
    expect((row.scanError, row.inLibrary), ('cloud_gone', 1));
    final got = await app.resolve(id) as Unplayable;
    expect(got.reason, UnplayableReason.missing);
    expect(got.origin, isA<CloudOrigin>());
  });

  _scoped('Song info asks a locked source nothing', (app) async {
    app.server.songs['s1'] = const CloudSongItem(
      accountUid: 'uid',
      locator: 's1',
      relPath: '',
      revision: 'r',
      serverTags: CloudSongTags(title: 'Changed'),
    );
    final id = await app.song('s1');
    await app.db.customStatement('UPDATE tracks SET in_library = 1');
    app.license.set(LicenseStatus.locked);
    Future<String?> open() async {
      final watch = app.container.listen(
        songDetailsProvider(TrackId(id)),
        (_, _) {},
      );
      await app.container.read(songDetailsProvider(TrackId(id)).future);
      await pumpEventQueue();
      watch.close();
      return (await app.db.select(app.db.tracks).getSingle()).title;
    }

    await open();
    expect(app.server.opened, 0);

    app.license.set(LicenseStatus.granted);
    await open();
    await until(
      () async =>
          (await app.db.select(app.db.tracks).getSingle()).title == 'Changed',
    );
  });

  _scoped('a source locked and granted again, and one without a source', (
    app,
  ) async {
    final song = await app.song('s1');
    final gone = await app.song('s2', scanError: 'cloud_gone');
    Future<Source> row() => (app.db.select(
      app.db.sources,
    )..where((s) => s.id.equals(app.sourceId))).getSingle();
    final before = await row();
    SyncPhase phase() =>
        app.container.read(cloudSyncProvider).status('uid').phase;

    final stream = await app.resolve(song) as RemoteStream;
    expect((stream.origin as CloudOrigin).kind, 'fake-cloud');

    app.license.set(LicenseStatus.locked);
    const locked = Unplayable(UnplayableReason.sourceLocked);
    expect(await app.resolve(song), locked);
    expect(await app.resolve(gone), locked);
    expect(phase(), isNot(SyncPhase.needsLogin));

    app.license.set(LicenseStatus.granted);
    expect(await app.resolve(song), isA<RemoteStream>());
    expect(await row(), before);
    expect(phase(), isNot(SyncPhase.needsLogin));

    final other = await _account(app.db, 'other', 'telegram');
    final theirs = await addTrack(
      app.db,
      other,
      locator: 't1',
      status: TrackStatus.remote,
    );
    Future<List<Object>> theirRows() async => [
      ...await (app.db.select(
        app.db.tracks,
      )..where((t) => t.sourceId.equals(other))).get(),
      ...await (app.db.select(
        app.db.sources,
      )..where((s) => s.id.equals(other))).get(),
    ];
    final kept = await theirRows();
    expect(
      await app.resolve(theirs),
      const Unplayable(UnplayableReason.sourceNotRegistered),
    );
    expect(await theirRows(), kept);
  });
}
