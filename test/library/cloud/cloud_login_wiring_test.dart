import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/data/cloud/cloud_connections.dart';
import 'package:hilody/src/library/data/cloud/cloud_login_vault.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_account_sessions.dart';
import 'package:hilody/src/library/state/cloud/cloud_login_vault_provider.dart';
import 'package:hilody/src/platform/domain/secret_store.dart';
import 'package:hilody/src/platform/state/secret_store_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_source_api/testing.dart';

import '../../database/support/test_db.dart';
import '../../support/fake_cloud_source.dart';
import '../../support/memory_settings_store.dart';
import 'fixture.dart';

class _Secrets implements SecretStore {
  final entries = <String, String>{};
  @override
  Future<String?> read(String name) async => entries[name];
  @override
  Future<void> write(String name, String value) async => entries[name] = value;
  @override
  Future<void> delete(String name) async => entries.remove(name);
}

class _Keyring extends FakeCloudSource {
  _Keyring(super.server);
  @override
  CloudSourceTraits get traits => const CloudSourceTraits(
    browseView: CloudBrowseView.library,
    savesCollections: false,
    scansIntoLibrary: false,
    hasFileNames: false,
    refreshesSongs: true,
    loginInKeyring: true,
    songsDirectlyInFolder: false,
  );
}

const _uid = 'acc';
const _old = 'hilody.cloud.$_uid.old';
const _new = 'hilody.cloud.$_uid.new';

void main() {
  late Fixture f;
  late AppDatabase db;
  late _Secrets secrets;
  late MemorySettingsStore settings;
  late FakeCloudServer server;
  late CloudLoginVault vault;
  late CloudConnections connections;
  late SourceHttpClient http;
  var registered = true;

  setUp(() async {
    registered = true;
    f = Fixture();
    db = f.db;
    secrets = _Secrets()..entries[_old] = '{"token":"one"}';
    settings = MemorySettingsStore();
    server = FakeCloudServer();
    vault = CloudLoginVault(db, secrets, settings);
    http = SourceHttpClient();
    final source = _Keyring(server);
    connections = CloudConnections(
      http: http,
      sourceOf: (_) => registered ? source : null,
      blockOf: (_) => null,
      vault: () => vault,
    );
    final id = await addSource(db, kind: source.kind, uid: _uid, root: '');
    await addMount(db, id, root: '');
    await (db.update(db.sources)..where((s) => s.id.equals(id))).write(
      const SourcesCompanion(
        credentialRef: Value(_old),
        configJson: Value('{"auth":{"token":"never read"}}'),
      ),
    );
  });
  tearDown(() async {
    http.close();
    await db.close();
  });

  Future<Source> row() => db.select(db.sources).getSingle();

  CloudAccountRepository repo() =>
      CloudAccountRepository(db, connections, f, f);

  Future<void> setRef(String ref) =>
      db.update(db.sources).write(SourcesCompanion(credentialRef: Value(ref)));

  test('an account opens with its keyring login and no database one', () async {
    connections.openAccount(await row());

    final request = server.requests.single;
    expect(request.storedAuth, isNull);
    expect(request.loginGeneration, _old);
    expect(await request.login!.read(), {'token': 'one'});
  });

  test('other sources keep the login of the database', () async {
    final other = CloudConnections(
      http: http,
      sourceOf: (_) => FakeCloudSource(server),
      blockOf: (_) => null,
      vault: () => vault,
    );

    other.openAccount(await row());

    final request = server.requests.single;
    expect(request.storedAuth, {'token': 'never read'});
    expect(request.login, isNull);
    expect(request.loginGeneration, isNull);
  });

  test(
    'a new sign-in replaces the connection, a saved session does not',
    () async {
      final sessions = CloudAccountSessions(
        db,
        connections,
        isNeedsLogin: (_) => false,
        onAuthFailed: (_) {},
      );
      addTearDown(sessions.close);
      await sessions.ready;
      StorageProvider current() =>
          (sessions.providerFor(_uid) as Ok).value as StorageProvider;
      final first = current();
      final end = sessions.borrow(first);

      await server.requests.single.login!.write({'token': 'two'});
      await pumpEventQueue();

      expect(secrets.entries[_old], '{"token":"two"}');
      expect(current(), same(first));
      expect(server.closed, 0);

      await setRef(_new);
      await until(() {
        sessions.providerFor(_uid);
        return server.opened == 2;
      });

      expect(server.requests.last.loginGeneration, _new);
      // The stream that borrowed the old one ends; then it closes and saves.
      final old = server.requests.first.login!;
      end();
      await old.write({'token': 'stale'});
      expect(secrets.entries[_old], '{"token":"two"}');
      expect(secrets.entries.containsKey(_new), isFalse);
    },
  );

  test('address and password are refused before any network call', () async {
    final accounts = repo();

    await expectLater(
      accounts.add('fake-cloud', '', 'u', 'secret', 'Cloud'),
      throwsStateError,
    );
    await expectLater(
      accounts.edit(_uid, password: 'secret'),
      throwsStateError,
    );

    expect(server.opened, 0);
    expect(await accounts.edit(_uid, displayName: 'Renamed'), isA<Edited>());
    expect((await row()).name, 'Renamed');
  });

  for (final known in [true, false]) {
    test('removing deletes the entry, kind registered: $known', () async {
      registered = known;

      await repo().remove(_uid);

      final after = await row();
      expect(after.deletedAt, isNotNull);
      expect(after.credentialRef, isNull);
      expect(secrets.entries, isEmpty);
    });
  }

  testWidgets('the app cleans the keyring up after its first frame', (
    tester,
  ) async {
    await tester.runAsync(() => settings.write(cloudLoginWaitingKey, [_new]));
    secrets.entries[_new] = '{}';
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        secretStoreProvider.overrideWithValue(secrets),
        settingsStoreProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(container.dispose);

    container.read(cloudLoginCleanupProvider);
    expect(secrets.entries, contains(_new));
    tester.binding.scheduleFrame();
    await tester.pump();
    await tester.runAsync(
      () => until(() => !secrets.entries.containsKey(_new)),
    );

    expect(secrets.entries.keys, [_old]);
  });
}
