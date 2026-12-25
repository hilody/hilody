import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_cover_import.dart';
import 'package:hilody/src/library/data/scan/native_cover_import.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/state/scan/album_grouping_settings.dart';
import 'package:hilody/src/library/state/scan/read_rules_settings.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/library_extension.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/cloud/browse/browse_track_writer_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_source_api/testing.dart';

import '../../database/support/test_db.dart';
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

class _App {
  _App({bool pro = false}) {
    registry = ExtensionRegistry()
      ..install(const [LibraryExtension()])
      ..addCloudSource(
        fakeCloudEntry(
          server,
          requiredFeature: pro ? const ProFeature('pro') : null,
        ),
      );
    db = openTestDb();
    final dir = Directory.systemTemp.createTempSync('fake-cloud-');
    addTearDown(() => dir.deleteSync(recursive: true));
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        extensionRegistryProvider.overrideWithValue(registry),
        licenseServiceProvider.overrideWithValue(license),
        cloudServicesOverride(
          limiter: limiter,
          metered: () => false,
          decode: (path, _) async => TagRead(path: path),
          saveCover: (_) async => 'cover',
        ),
        appPathsProvider.overrideWithValue(TestAppPaths.single(dir)),
        currentReadRulesProvider.overrideWithValue(LibraryReadRules.defaults),
        albumGroupingRunnerProvider.overrideWithValue(
          AlbumGroupingRunner(db: db, grouping: AlbumGrouping.new),
        ),
        subsonicCoverImportProvider.overrideWithValue(
          SubsonicCoverImport(db, dir.path, importer: _Importer()),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await license.controller.close();
      await limiter.dispose();
      await db.close();
    });
  }

  final server = FakeCloudServer();
  final license = _License();
  final limiter = HostLimiter();
  late final ExtensionRegistry registry;
  late final AppDatabase db;
  late final ProviderContainer container;

  CloudAccountRepository get repo =>
      container.read(cloudAccountRepositoryProvider);

  Future<AccountResult> add([
    String code = 'code-1',
    CloudAccountRepository? through,
  ]) => (through ?? repo).add('fake-cloud', '', null, code, 'Fake');

  Future<String> create() async => (await add(
    'code-1',
    checkingRepository(repo, CancelToken()),
  ) as Added).uid;

  Future<Source> row(String uid) async =>
      (await repo.accounts.find(uid))!.source;

  /// The provider the sessions cache for [uid].
  Future<StorageProvider> play(String uid) async {
    final sessions = container.read(cloudAccountSessionsProvider);
    await until(() => sessions.live(uid) != null);
    return sessions
        .providerFor(uid)
        .fold((p) => p, (e) => fail('no provider: ${e.name}'));
  }

  Future<void> gone(String uid) => until(
    () => container.read(cloudAccountSessionsProvider).live(uid) == null,
  );

  /// Opened and never given back.
  int get held => server.opened - server.closed;

  Future<Track> track() => db.select(db.tracks).getSingle();

  /// A library song of [uid] stored as `s1`.
  Future<TrackId> song(String uid) async {
    final id = await addTrack(
      db,
      (await row(uid)).id,
      locator: 's1',
      title: 'Old',
      status: TrackStatus.remote,
    );
    await db.customStatement('UPDATE tracks SET in_library = 1');
    return TrackId(id);
  }

  /// A new touch each time, so the refresh throttle does not hold it back.
  void refresh(TrackId id) {
    container.invalidate(cloudPlayTouchProvider);
    container.read(cloudPlayTouchProvider).refreshSubsonicSong(id);
  }

  Future<void> reaches(bool Function(Track) test) =>
      until(() async => test(await track()));
}

class _Importer implements CoverImporter {
  @override
  Future<CoverImportResult> import({
    required String path,
    required String outDir,
    Object? crop,
  }) async => const CoverImportResult.done(key: 'new-cover');
}

CloudSongItem _item(String locator, {String title = 'New'}) => CloudSongItem(
  accountUid: '',
  locator: locator,
  relPath: '',
  revision: 'r2',
  serverTags: CloudSongTags(
    title: title,
    coverRef: 'c1',
    album: 'B',
    artists: const ['A'],
    durationMs: 1000,
  ),
);

Object? _cause(Object error) =>
    error is ProviderException ? error.exception : error;

final _locked = throwsA(
  predicate(
    (Object e) => switch (_cause(e)) {
      CloudSourceBlocked(:final reason) => reason == CloudSourceBlock.locked,
      _ => false,
    },
    'CloudSourceBlocked(locked)',
  ),
);

void main() {
  test('the sign-in names the account and its stored login plays', () async {
    final app = _App();
    final uid = await app.create();
    expect(uid, sourceUidForRemote('fake-cloud', 'fake-77', ''));
    final source = await app.row(uid);
    expect(source.account, 'fake-77');
    expect(source.root, '');
    expect(source.configJson, contains('token-code-1'));
    expect(await app.add(), isA<AlreadyAdded>());

    app.server.files['song'] = List.generate(16, (i) => i);
    final provider = await app.play(uid);
    expect(app.server.requests.last.accountUid, uid);
    await checkOpenRange(provider, 'song', app.server.files['song']!);
  });

  test('a removed account gives its provider back', () async {
    final app = _App();
    final uid = await app.create();
    await app.play(uid);
    await app.repo.remove(uid);
    await app.gone(uid);
    await pumpEventQueue();
    expect(app.server.opened, greaterThan(0));
    expect(app.held, 0);
  });

  test('an edit checks with its own provider and gives both back', () async {
    final app = _App();
    final uid = await app.create();
    final cached = await app.play(uid);
    final opened = app.server.opened;
    await app.repo.edit(uid, password: 'code-2');
    expect(app.server.opened, opened + 1);
    expect(app.server.requests.last.accountUid, isNull);
    expect(app.server.requests.last.password, 'code-2');
    await until(() => app.server.closed >= opened);
    await pumpEventQueue();
    expect(app.held, 0);
    expect(await app.play(uid), isNot(same(cached)));
  });

  test('a refused check stores nothing and gives its provider back', () async {
    final app = _App();
    await expectLater(app.add('wrong'), throwsA(isA<SourceError>()));
    expect(await app.db.select(app.db.sources).get(), isEmpty);
    expect(app.server.opened, 1);
    expect(app.held, 0);
  });

  test('a cancelled check gives its provider back', () async {
    final app = _App();
    final token = CancelToken();
    final add = app.add('code-1', checkingRepository(app.repo, token));
    token.cancel();
    await expectLater(add, throwsA(isA<SourceError>()));
    expect(app.server.opened, 1);
    expect(app.held, 0);
  });

  test('disposing the services closes what is still open', () async {
    final app = _App();
    final uid = await app.create();
    final source = await app.row(uid);
    app.container.read(cloudServicesProvider).connections.openAccount(source);
    expect(app.held, 1);
    app.container.dispose();
    await pumpEventQueue();
    expect(app.held, 0);
  });

  test('the exit hook closes what is still open', () async {
    final app = _App();
    final uid = await app.create();
    await app.play(uid);
    expect(app.held, 1);
    for (final hook in app.registry.beforeExitHooks) {
      await hook(app.container);
    }
    expect(app.held, 0);
  });

  test('a watched storage provider is closed with its account', () async {
    final app = _App();
    final uid = await app.create();
    await app.play(uid);
    final watch = app.container.listen(cloudStorageProvider(uid), (_, _) {});
    addTearDown(watch.close);
    await app.container.read(cloudStorageProvider(uid).future);
    expect(app.held, 2);
    await app.repo.remove(uid);
    await until(() => app.held == 0);
  });

  test('a removed account is added again as the same one', () async {
    final app = _App();
    final uid = await app.create();
    await app.repo.remove(uid);
    for (final account in ['fake-77', null]) {
      await (app.db.update(app.db.sources)..where((s) => s.uid.equals(uid)))
          .write(SourcesCompanion(account: Value(account)));
      final prefill = (await app.repo.reAddPrefill(uid))!;
      expect(prefill.kind, 'fake-cloud');
      expect(prefill.address, '');
      expect(prefill.username, account);
    }
    await (app.db.update(app.db.sources)..where((s) => s.uid.equals(uid)))
        .write(const SourcesCompanion(account: Value('fake-77')));
    expect((await app.add() as Added).uid, uid);
  });

  test(
    'a locked source adds and browses nothing, and keeps its login',
    () async {
      final app = _App(pro: true);
      final uid = await app.create();
      final before = await app.row(uid);
      final sync = app.container.read(cloudSyncProvider);
      final CloudSyncStatus status = sync.status(uid);
      app.license.set(LicenseStatus.locked);

      await expectLater(app.add(), _locked);
      final watch = app.container.listen(cloudStorageProvider(uid), (_, _) {});
      addTearDown(watch.close);
      await expectLater(
        app.container.read(cloudStorageProvider(uid).future),
        _locked,
      );
      expect(await app.row(uid), before);
      expect(sync.status(uid), same(status));

      app.license.set(LicenseStatus.granted);
      app.container.invalidate(cloudStorageProvider(uid));
      await app.container.read(cloudStorageProvider(uid).future);
      expect(app.server.requests.last.password, isNull);
      expect(app.server.requests.last.accountUid, uid);
    },
  );

  test('a playing song takes what the server says now', () async {
    final app = _App();
    final uid = await app.create();
    final id = await app.song(uid);
    app.server.songs['s1'] = _item('s1');
    app.server.covers['c1'] = Uint8List.fromList([137, 80, 78, 71]);
    app.refresh(id);
    await app.reaches((t) => t.coverKey == 'new-cover');
    final track = await app.track();
    expect((track.title, track.revision), ('New', 'r2'));
  });

  test('a song the server no longer has is lost until it is back', () async {
    final app = _App();
    final uid = await app.create();
    final id = await app.song(uid);
    app.refresh(id);
    await app.reaches((t) => t.scanError == 'cloud_gone');
    app.server.songs['s1'] = _item('s1');
    app.refresh(id);
    await app.reaches((t) => t.scanError == null);
  });

  test('saving keeps the server tags and finds a lost song again', () async {
    final app = _App();
    final uid = await app.create();
    final writer = app.container.read(browseTrackWriterProvider);
    await writer.addToLibrary(uid, [_item('old')]);
    final before = await app.track();
    expect((before.title, before.tagsVersion), ('New', cloudTagsVersion));
    final details = await app.db.select(app.db.trackDetails).getSingle();
    expect(details.coverSrc, 'c1');
    await app.db.customStatement("UPDATE tracks SET scan_error = 'cloud_gone'");

    await writer.addToLibrary(uid, [_item('new')]);
    final after = await app.track();
    expect((after.locator, after.uid), ('new', before.uid));
  });
}
