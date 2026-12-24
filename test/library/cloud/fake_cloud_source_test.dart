import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:flutter_test/flutter_test.dart';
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
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_source_api/testing.dart';

import '../../database/support/test_db.dart';
import '../../support/fake_cloud_source.dart';
import '../../support/memory_settings_store.dart';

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
}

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
}
