import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/cloud/cloud_login_vault.dart';
import 'package:hilody/src/platform/domain/secret_store.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../database/support/test_db.dart';
import '../../support/memory_settings_store.dart';

/// A keyring that can hang or fail, call by call.
class _Secrets implements SecretStore {
  final entries = <String, String>{};
  final log = <String>[];
  bool failDelete = false;

  /// When set, a write stores only once it completes.
  Completer<void>? holdWrite;

  /// The delete happens, and the call never answers.
  bool hangAfterDelete = false;
  final reached = Completer<void>();

  @override
  Future<String?> read(String name) async => entries[name];

  @override
  Future<void> write(String name, String value) async {
    log.add('write');
    if (holdWrite case final hold?) {
      if (!reached.isCompleted) reached.complete();
      await hold.future;
    }
    entries[name] = value;
  }

  @override
  Future<void> delete(String name) async {
    if (failDelete) throw StateError('locked $name');
    entries.remove(name);
    if (hangAfterDelete) {
      reached.complete();
      await Completer<void>().future;
    }
  }
}

class _Settings extends MemorySettingsStore {
  _Settings(this.log);
  final List<String> log;

  @override
  Future<void> flush() async {
    await Future<void>(() {});
    log.add('flush');
  }
}

/// Where the app is killed: the call never answers.
Future<void> _killed(Completer<void> reached) {
  reached.complete();
  return Completer<void>().future;
}

const _uid = 'acc';

void main() {
  late AppDatabase db;
  late _Secrets secrets;
  late _Settings settings;

  setUp(() async {
    db = openTestDb();
    secrets = _Secrets();
    settings = _Settings(secrets.log);
  });
  tearDown(() => db.close());

  CloudLoginVault vault({Duration limit = const Duration(days: 1)}) =>
      CloudLoginVault(db, secrets, settings, limit: limit);

  Future<Source?> row() => (db.select(
    db.sources,
  )..where((s) => s.uid.equals(_uid))).getSingleOrNull();

  Future<void> save(String? ref, {bool removed = false}) async {
    if (await row() == null) {
      await addSource(db, kind: 'fake-cloud', uid: _uid);
    }
    await (db.update(db.sources)..where((s) => s.uid.equals(_uid))).write(
      SourcesCompanion(
        credentialRef: Value(ref),
        deletedAt: Value(removed ? 5 : null),
      ),
    );
  }

  Object? waiting() => settings.read(cloudLoginWaitingKey);

  Future<String> signIn(String token, [CloudLoginVault? of]) async {
    await (of ?? vault()).replace(_uid, {'token': token}, save);
    return (await row())!.credentialRef!;
  }

  Future<Map<String, Object?>?> stored(CloudLoginVault of) async =>
      of.loginOf((await row())!).read();

  test('a sign-in stores a new entry and drops the one it replaces', () async {
    final first = await signIn('one');
    final second = await signIn('two');

    expect(first, startsWith('hilody.cloud.$_uid.'));
    expect(second, isNot(first));
    expect(secrets.entries.keys, [second]);
    expect(waiting(), isNull);
    expect(await stored(vault()), {'token': 'two'});
  });

  test('the waiting list is on disk before the entry is stored', () async {
    await signIn('one');

    expect(secrets.log, ['flush', 'write']);
  });

  test('a refused account stores nothing', () async {
    final old = await signIn('one');

    final done = await vault().replace(
      _uid,
      {'token': 'two'},
      save,
      wanted: (row) => row == null,
    );

    expect(done, isFalse);
    expect(secrets.entries.keys, [old]);
    expect(waiting(), isNull);
  });

  test('a failed database write drops the new entry only', () async {
    final old = await signIn('one');

    await expectLater(
      vault().replace(_uid, {'token': 'two'}, (_) => throw StateError('db')),
      throwsStateError,
    );

    expect(secrets.entries.keys, [old]);
    expect(waiting(), isNull);
  });

  group('the app is killed', () {
    Future<void> restart() => vault().cleanUp();

    test('after the name is noted, before the entry is stored', () async {
      secrets.holdWrite = Completer();
      unawaited(signIn('one'));
      await secrets.reached.future;
      expect(waiting(), isNotNull);

      await restart();

      expect(secrets.entries, isEmpty);
      expect(waiting(), isNull);
    });

    for (final removedBefore in [false, true]) {
      test(
        'adding${removedBefore ? ' again' : ''}, before the database',
        () async {
          if (removedBefore) await save(null, removed: true);
          final reached = Completer<void>();
          unawaited(
            vault().replace(_uid, {'token': 'one'}, (_) => _killed(reached)),
          );
          await reached.future;
          expect(secrets.entries, hasLength(1));

          await restart();

          expect(secrets.entries, isEmpty);
          expect(waiting(), isNull);
        },
      );
    }

    test('signing in again, before the database', () async {
      final old = await signIn('one');
      final reached = Completer<void>();
      unawaited(
        vault().replace(_uid, {'token': 'two'}, (_) => _killed(reached)),
      );
      await reached.future;
      expect(secrets.entries, hasLength(2));

      await restart();

      expect(secrets.entries.keys, [old]);
      expect(waiting(), isNull);
    });

    test('after the database, before the old entry is deleted', () async {
      await signIn('one');
      final reached = Completer<void>();
      unawaited(
        vault().replace(_uid, {'token': 'two'}, (ref) async {
          await save(ref);
          await _killed(reached);
        }),
      );
      await reached.future;

      await restart();

      expect(secrets.entries.keys, [(await row())!.credentialRef]);
      expect(await stored(vault()), {'token': 'two'});
      expect(waiting(), isNull);
    });

    test('removing, after the sign-out, before the database', () async {
      final old = await signIn('one');
      final reached = Completer<void>();
      unawaited(vault().remove(_uid, () => _killed(reached)));
      await reached.future;

      await restart();

      expect(secrets.entries.keys, [old]);
      expect(waiting(), isNull);
    });

    test('removing, after the database, before the entry is deleted', () async {
      await signIn('one');
      final reached = Completer<void>();
      unawaited(
        vault().remove(_uid, () async {
          await save(null, removed: true);
          await _killed(reached);
        }),
      );
      await reached.future;
      expect(secrets.entries, hasLength(1));

      await restart();

      expect(secrets.entries, isEmpty);
      expect(waiting(), isNull);
    });

    test('after the entry is deleted, before its name is dropped', () async {
      await signIn('one');
      secrets.hangAfterDelete = true;
      unawaited(vault().remove(_uid, () => save(null, removed: true)));
      await secrets.reached.future;
      expect(waiting(), isNotNull);
      secrets.hangAfterDelete = false;

      await restart();

      expect(waiting(), isNull);
    });

    test('after a write was given up on, and it lands later', () async {
      final hold = secrets.holdWrite = Completer();
      final first = vault(limit: Duration.zero);

      await expectLater(
        signIn('one', first),
        throwsA(
          isA<SourceError>()
              .having((e) => e.kind, 'kind', SourceErrorKind.unreachable)
              .having((e) => e.loginStoreUnavailable, 'flag', isTrue),
        ),
      );
      expect(waiting(), isNotNull, reason: 'the write may still land');
      hold.complete();
      await pumpEventQueue();
      expect(secrets.entries, hasLength(1));

      await restart();

      expect(secrets.entries, isEmpty);
      expect(waiting(), isNull);
    });
  });

  test(
    'a late write of a removed account is deleted at the next start',
    () async {
      await signIn('one');
      final first = vault(limit: Duration.zero);
      final login = first.loginOf((await row())!);
      final hold = secrets.holdWrite = Completer();
      await expectLater(
        login.write({'token': 'two'}),
        throwsA(isA<SourceError>()),
      );
      await first.remove(_uid, () => save(null, removed: true));
      hold.complete();
      await pumpEventQueue();
      expect(secrets.entries, hasLength(1));

      await vault().cleanUp();

      expect(secrets.entries, isEmpty);
      expect(waiting(), isNull);
    },
  );

  test('cleaning up leaves entries that are not on the waiting list', () async {
    secrets.entries['hilody.cloud.$_uid.other-install'] = '{}';
    secrets.entries['hilody.account.refresh_token'] = 'pro';

    await vault().cleanUp();

    expect(secrets.entries, hasLength(2));
  });

  test('an account removed by an older app loses its entry', () async {
    final old = await signIn('one');
    await save(old, removed: true);

    await vault().cleanUp();

    expect(secrets.entries, isEmpty);
    expect((await row())!.credentialRef, isNull);
  });

  test('an entry that cannot be deleted is tried at the next start', () async {
    await signIn('one');
    secrets.failDelete = true;
    await vault().remove(_uid, () => save(null, removed: true));
    expect(secrets.entries, hasLength(1));
    expect(waiting(), isNotNull);

    secrets.failDelete = false;
    await vault().cleanUp();

    expect(secrets.entries, isEmpty);
    expect(waiting(), isNull);
  });

  test('a revoked login writes nothing', () async {
    await signIn('one');
    final of = vault();
    final signedInAgain = of.loginOf((await row())!);
    final second = await signIn('two', of);

    await signedInAgain.write({'token': 'stale'});

    expect(secrets.entries.keys, [second]);
    expect(await stored(of), {'token': 'two'});

    final removed = of.loginOf((await row())!);
    await of.remove(_uid, () => save(null, removed: true));
    await removed.write({'token': 'stale'});

    expect(secrets.entries, isEmpty);
  });

  test('a revoked login does not read as not signed in', () async {
    await signIn('one');
    final of = vault();
    final first = of.loginOf((await row())!);
    await signIn('two', of);
    final cancelled = throwsA(
      isA<SourceError>().having(
        (e) => e.kind,
        'kind',
        SourceErrorKind.cancelled,
      ),
    );

    await expectLater(first.read(), cancelled);

    final second = of.loginOf((await row())!);
    await of.remove(_uid, () => save(null, removed: true));
    await expectLater(second.read(), cancelled);
  });

  test('cleaning up waits for a sign-in that is being stored', () async {
    final of = vault();
    final gate = Completer<void>();
    final signingIn = of.replace(_uid, {'token': 'one'}, (ref) async {
      await gate.future;
      await save(ref);
    });
    await pumpEventQueue();
    expect(secrets.entries, hasLength(1));
    final cleaning = of.cleanUp();
    await pumpEventQueue();
    gate.complete();
    await Future.wait([signingIn, cleaning]);

    expect(await stored(of), {'token': 'one'});
    expect(waiting(), isNull);
  });

  test('an account that cannot be read keeps its entry', () async {
    await signIn('one');
    await vault().replace(_uid, {'token': 'two'}, (ref) async {
      await save(ref);
      await db.customStatement('ALTER TABLE sources RENAME TO hidden');
    });
    await db.customStatement('ALTER TABLE hidden RENAME TO sources');

    expect(secrets.entries, hasLength(2));
    expect(waiting(), isNotNull);
    expect(await stored(vault()), {'token': 'two'});
  });

  test('a write waits for the change that revokes it', () async {
    await signIn('one');
    final of = vault();
    final login = of.loginOf((await row())!);
    final gate = Completer<void>();
    final removing = of.remove(_uid, () async {
      await gate.future;
      await save(null, removed: true);
    });
    final writing = login.write({'token': 'late'});
    await pumpEventQueue();
    expect(secrets.entries.values.single, '{"token":"one"}');
    gate.complete();
    await Future.wait([removing, writing]);

    expect(secrets.entries, isEmpty);
  });

  for (final removeFirst in [true, false]) {
    test(
      'removing and adding again at once, remove first: $removeFirst',
      () async {
        await signIn('one');
        final of = vault();
        Future<void> remove() =>
            of.remove(_uid, () => save(null, removed: true));
        Future<void> add() => of.replace(_uid, {'token': 'two'}, save);

        await Future.wait(removeFirst ? [remove(), add()] : [add(), remove()]);

        final after = (await row())!;
        expect(secrets.entries.keys, [
          if (after.deletedAt == null) after.credentialRef,
        ]);
      },
    );
  }

  test('an empty keyring reads as not signed in', () async {
    await save('hilody.cloud.$_uid.gone');

    expect(await stored(vault()), isNull);
  });

  testWidgets('keyring calls run in turn, each given up after three seconds', (
    tester,
  ) async {
    final account = (await tester.runAsync(() async {
      await save('hilody.cloud.$_uid.name');
      return row();
    }))!;
    final hung = _Hung();
    final login = CloudLoginVault(db, hung, settings).loginOf(account);
    final errors = <Object>[];
    void read() => unawaited(
      login.read().then((_) {}, onError: (Object e) => errors.add(e)),
    );
    read();
    read();

    await tester.pump(const Duration(milliseconds: 2999));
    expect(errors, isEmpty);
    expect(hung.reads, 1);

    await tester.pump(const Duration(milliseconds: 1));
    expect((errors.single as SourceError).loginStoreUnavailable, isTrue);
    expect((errors.single as SourceError).kind, SourceErrorKind.unreachable);
    expect(hung.reads, 2);

    await tester.pump(const Duration(seconds: 3));
    expect(errors, hasLength(2));
  });

  test('a failure logs no name and no secret', () async {
    final records = <String>[];
    final sub = Logger.root.onRecord.listen(
      (r) => records.add('${r.message} ${r.error ?? ''}'),
    );
    addTearDown(sub.cancel);
    final name = await signIn('secret-token');
    secrets.failDelete = true;

    await vault().remove(_uid, () => save(null, removed: true));

    expect(records, isNotEmpty);
    expect(records.join(), isNot(contains(name)));
    expect(records.join(), isNot(contains('secret-token')));
  });
}

class _Hung implements SecretStore {
  int reads = 0;
  @override
  Future<String?> read(String name) {
    reads++;
    return Completer<String?>().future;
  }

  @override
  Future<void> write(String name, String value) => Completer<void>().future;
  @override
  Future<void> delete(String name) => Completer<void>().future;
}
