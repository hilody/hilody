import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/data/cloud/cloud_connections.dart';
import 'package:hilody/src/library/data/cloud/cloud_login_vault.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/library_extension.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/scan/album_grouping_settings.dart';
import 'package:hilody/src/library/state/scan/read_rules_settings.dart';
import 'package:hilody/src/platform/domain/secret_store.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/secret_store_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import '../../support/fake_cloud_source.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';

class _Secrets implements SecretStore {
  final entries = <String, String>{};
  bool failWrite = false, failRead = false;

  /// Run while an entry is being stored.
  void Function()? onWrite;
  @override
  Future<String?> read(String name) async {
    if (failRead) throw StateError('closed');
    return entries[name];
  }

  @override
  Future<void> write(String name, String value) async {
    if (failWrite) throw StateError('closed');
    onWrite?.call();
    entries[name] = value;
  }

  @override
  Future<void> delete(String name) async => entries.remove(name);
}

class _App {
  _App() {
    final registry = ExtensionRegistry()
      ..install(const [LibraryExtension()])
      ..addCloudSource(fakeLoginEntry(server));
    db = openTestDb();
    final dir = Directory.systemTemp.createTempSync('signed-in-');
    addTearDown(() => dir.deleteSync(recursive: true));
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: <Override>[
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(settings),
        secretStoreProvider.overrideWithValue(secrets),
        extensionRegistryProvider.overrideWithValue(registry),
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
      ],
    );
    addTearDown(() async {
      container.dispose();
      await limiter.dispose();
      await db.close();
    });
  }

  final server = FakeCloudServer();
  final secrets = _Secrets();
  final settings = MemorySettingsStore();
  final limiter = HostLimiter();
  late final AppDatabase db;
  late final ProviderContainer container;

  CloudAccountRepository get repo =>
      container.read(cloudAccountRepositoryProvider);

  /// The repository with a short limit for close and sign out.
  CloudAccountRepository get impatient {
    final repo = this.repo;
    return CloudAccountRepository(
      repo.db,
      repo.connections,
      repo.sync,
      repo.events,
      limit: const Duration(milliseconds: 50),
    );
  }

  Future<AccountResult> add(
    String token, {
    String who = 'ann',
    CloudAccountRepository? through,
    CancelToken? cancel,
  }) => (through ?? repo).addSignedIn(
    'fake-login',
    {'token': token, 'who': who},
    'Name of $token',
    cancel: cancel,
  );

  Future<List<Source>> rows() => db.select(db.sources).get();

  Future<Source> row() => db.select(db.sources).getSingle();

  /// The tokens in the keyring.
  List<String> get tokens => [
    for (final entry in secrets.entries.values)
      RegExp(r'"token":"([^"]*)"').firstMatch(entry)![1]!,
  ];

  Object? get waiting => settings.read(cloudLoginWaitingKey);

  int get held => server.opened - server.closed;

  Future<void> settled() => until(() => held == 0, what: 'all closed');

  /// Nothing of a sign-in is left but its sign out.
  Future<void> nothingKept(String token) async {
    await settled();
    expect(await rows(), isEmpty);
    expect(secrets.entries, isEmpty);
    expect(waiting, isNull);
    expect(server.signedOut, [token]);
  }
}

final _sourceError = throwsA(isA<SourceError>());

void main() {
  test('a sign-in is stored in the keyring, never in the database', () async {
    final app = _App();

    final uid = (await app.add('one') as Added).uid;

    final row = await app.row();
    expect(uid, sourceUidForRemote('fake-login', 'ann', ''));
    expect(row.account, 'ann');
    expect(row.name, 'Name of one');
    expect(row.configJson, isNot(contains('one')));
    expect(app.secrets.entries.keys, [row.credentialRef]);
    expect(app.tokens, ['one']);
    expect(app.server.signedOut, isEmpty);
    expect(app.server.requests.single.accountUid, isNull);
    expect(app.held, 0);
  });

  test('the check is closed before the account is written', () async {
    final app = _App();
    final close = Completer<void>();
    app.server.holdClose = close.future;

    final add = app.add('one');
    await until(() => app.server.opened == 1);
    await pumpEventQueue();

    expect(await app.rows(), isEmpty);
    expect(app.secrets.entries, isEmpty);
    close.complete();
    expect(await add, isA<Added>());
  });

  test('a check that never closes does not hold the user', () async {
    final app = _App();
    app.server.holdClose = Completer<void>().future;

    await expectLater(app.add('one', through: app.impatient), _sourceError);

    expect(await app.rows(), isEmpty);
    expect(app.server.signedOut, ['one']);
  });

  test('a signed-in account keeps its session', () async {
    final app = _App();
    final uid = (await app.add('one') as Added).uid;
    final old = (await app.row()).credentialRef;

    final again = await app.add('two');

    expect((again as AlreadyAdded).uid, uid);
    expect((await app.row()).credentialRef, old);
    expect(app.tokens, ['one']);
    expect(app.server.signedOut, ['two']);
    await app.settled();
  });

  for (final (why, spoil) in <(String, void Function(_App, String))>[
    (
      'was reported as needing it',
      (app, uid) => app.container.read(cloudSyncProvider).reportAuthFailed(uid),
    ),
    ('has no stored session', (app, _) => app.secrets.entries.clear()),
    (
      'has a keyring that cannot be read',
      (app, _) => app.secrets.failRead = true,
    ),
  ]) {
    test('an account that $why takes the new session', () async {
      final app = _App();
      final uid = (await app.add('one') as Added).uid;
      final old = (await app.row()).credentialRef;
      spoil(app, uid);

      final again = await app.add('two');

      expect((again as Added).uid, uid);
      final row = await app.row();
      expect(row.credentialRef, isNot(old));
      expect(row.name, 'Name of one');
      expect(app.tokens, ['two']);
      expect(app.server.signedOut, isEmpty);
      expect(
        app.container.read(cloudSyncProvider).status(uid).phase,
        isNot(SyncPhase.needsLogin),
      );
    });
  }

  test('adding a removed account revives it and its songs', () async {
    final app = _App();
    final uid = (await app.add('one') as Added).uid;
    final track = await addTrack(app.db, (await app.row()).id, locator: 's1');
    await app.repo.remove(uid);
    Future<Track> song() => (app.db.select(
      app.db.tracks,
    )..where((t) => t.id.equals(track))).getSingle();
    expect((await song()).status, TrackStatus.hidden);

    expect((await app.add('two') as Added).uid, uid);

    expect((await app.row()).deletedAt, isNull);
    expect((await app.row()).name, 'Name of two');
    expect((await song()).status, TrackStatus.missing);
    expect(app.tokens, ['two']);
  });

  test('two adds of one account keep one session', () async {
    final app = _App();

    final results = await Future.wait([app.add('one'), app.add('two')]);

    expect(results.whereType<Added>(), hasLength(1));
    expect(results.whereType<AlreadyAdded>(), hasLength(1));
    expect(app.tokens, hasLength(1));
    expect(app.server.signedOut, hasLength(1));
    expect(app.server.signedOut, isNot(contains(app.tokens.single)));
    await app.settled();
  });

  test('a refused sign-in stores nothing and is signed out', () async {
    final app = _App();
    app.server.dead.add('one');

    await expectLater(app.add('one'), _sourceError);

    await app.nothingKept('one');
  });

  test('a session is signed out only after its check closed', () async {
    final app = _App();
    final connect = Completer<void>();
    app.server.holdConnect = connect.future;
    final token = CancelToken();

    final add = app.add(
      'one',
      through: checkingRepository(app.repo, token),
      cancel: token,
    );
    final failed = expectLater(add, _sourceError);
    await until(() => app.server.opened == 1);
    token.cancel();
    await failed;

    expect(app.server.signedOut, isEmpty);
    expect(app.server.opened, 1);
    connect.complete();
    await until(() => app.server.signedOut.isNotEmpty);
    await app.nothingKept('one');
  });

  test('cancelled while the check closes', () async {
    final app = _App();
    final close = Completer<void>();
    app.server.holdClose = close.future;
    final token = CancelToken();

    final failed = expectLater(app.add('one', cancel: token), _sourceError);
    await until(() => app.server.opened == 1);
    await pumpEventQueue();
    token.cancel();
    close.complete();
    await failed;

    await app.nothingKept('one');
  });

  test('cancelled while the session is stored', () async {
    final app = _App();
    final token = CancelToken();
    app.secrets.onWrite = token.cancel;

    await expectLater(app.add('one', cancel: token), _sourceError);

    await app.nothingKept('one');
  });

  test('a keyring that does not store leaves nothing', () async {
    final app = _App();
    app.secrets.failWrite = true;

    await expectLater(app.add('one'), _sourceError);

    await app.nothingKept('one');
  });

  test('a database that does not write leaves nothing', () async {
    final app = _App();
    await app.db.customStatement(
      'CREATE TRIGGER refuse BEFORE INSERT ON sources '
      "BEGIN SELECT RAISE(ABORT, 'no'); END",
    );

    await expectLater(app.add('one'), throwsA(anything));

    await app.nothingKept('one');
  });

  test('signing in again replaces the session and lifts the block', () async {
    final app = _App();
    final uid = (await app.add('one') as Added).uid;
    final old = (await app.row()).credentialRef;
    final sync = app.container.read(cloudSyncProvider)..reportAuthFailed(uid);

    expect(
      await app.repo.signInAgain(uid, {'token': 'two', 'who': 'ann'}),
      isTrue,
    );

    expect((await app.row()).credentialRef, isNot(old));
    expect(app.tokens, ['two']);
    expect(app.waiting, isNull);
    expect(sync.status(uid).phase, SyncPhase.idle);
    expect(app.server.signedOut, isEmpty);
    await app.settled();
  });

  test('signing in again as someone else is refused', () async {
    final app = _App();
    final uid = (await app.add('one') as Added).uid;
    final before = await app.row();
    final sync = app.container.read(cloudSyncProvider)..reportAuthFailed(uid);

    expect(
      await app.repo.signInAgain(uid, {'token': 'two', 'who': 'bob'}),
      isFalse,
    );

    expect(await app.row(), before);
    expect(app.tokens, ['one']);
    expect(app.server.signedOut, ['two']);
    expect(sync.status(uid).phase, SyncPhase.needsLogin);
    await app.settled();
  });

  test('signing in to a removed account is signed out', () async {
    final app = _App();
    final uid = (await app.add('one') as Added).uid;
    await app.repo.remove(uid);
    app.server.signedOut.clear();

    await expectLater(
      app.repo.signInAgain(uid, {'token': 'two', 'who': 'ann'}),
      throwsStateError,
    );

    expect((await app.row()).deletedAt, isNotNull);
    expect(app.secrets.entries, isEmpty);
    expect(app.server.signedOut, ['two']);
  });

  test('a sign-in again that is not stored keeps the old session', () async {
    final app = _App();
    final uid = (await app.add('one') as Added).uid;
    final before = await app.row();
    app.secrets.failWrite = true;

    await expectLater(
      app.repo.signInAgain(uid, {'token': 'two', 'who': 'ann'}),
      _sourceError,
    );

    expect(await app.row(), before);
    expect(app.tokens, ['one']);
    expect(app.server.signedOut, ['two']);
  });

  group('removing', () {
    test('signs the stored session out, then deletes it', () async {
      final app = _App();
      final uid = (await app.add('one') as Added).uid;

      expect(await app.repo.remove(uid), isTrue);

      expect(app.server.signedOut, ['one']);
      expect((await app.row()).deletedAt, isNotNull);
      expect((await app.row()).credentialRef, isNull);
      expect(app.secrets.entries, isEmpty);
      await app.settled();
    });

    test('a sign out that hangs does not keep the account', () async {
      final app = _App();
      final uid = (await app.add('one') as Added).uid;
      app.server.onSignOut = (_) => Completer<void>().future;

      expect(await app.impatient.remove(uid), isFalse);

      expect((await app.row()).deletedAt, isNotNull);
      expect(app.secrets.entries, isEmpty);
      // The one that hangs lost its connection.
      await app.settled();
    });

    test('waits 5 seconds for a sign out', () {
      expect(_App().repo.limit, const Duration(seconds: 5));
    });

    test('a source that stores while it signs out is not blocked', () async {
      final app = _App();
      final uid = (await app.add('one') as Added).uid;
      app.server.onSignOut = (request) =>
          request.login!.write({'token': 'last', 'who': 'ann'});

      expect(await app.repo.remove(uid), isTrue);

      expect(app.secrets.entries, isEmpty);
      expect(app.waiting, isNull);
    });

    test('does not call the server without a network', () async {
      final app = _App();
      final uid = (await app.add('one') as Added).uid;
      final repo = app.repo;
      final offline = CloudAccountRepository(
        repo.db,
        repo.connections,
        repo.sync,
        repo.events,
        isOffline: () => true,
      );

      expect(await offline.remove(uid), isFalse);

      expect(app.server.signedOut, isEmpty);
      expect(app.secrets.entries, isEmpty);
      await app.settled();
    });

    test('a kind this build does not have is not signed out', () async {
      final app = _App();
      final uid = (await app.add('one') as Added).uid;
      await app.db
          .update(app.db.sources)
          .write(const SourcesCompanion(kind: Value('gone')));

      expect(await app.repo.remove(uid), isFalse);

      expect(app.server.signedOut, isEmpty);
      expect(app.secrets.entries, isEmpty);
    });
  });

  test('only a keyring source takes a finished sign-in', () async {
    final app = _App();
    final repo = CloudAccountRepository(
      app.db,
      CloudConnections(
        http: app.repo.connections.http,
        sourceOf: (_) => FakeCloudSource(app.server),
        blockOf: (_) => null,
      ),
      app.repo.sync,
      app.repo.events,
    );

    await expectLater(app.add('one', through: repo), throwsStateError);
    expect(app.server.opened, 0);
  });
}
