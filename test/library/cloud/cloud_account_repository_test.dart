import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/data/cloud/cloud_credentials.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show checkingRepository;

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../database/support/test_db.dart' show addTrack;
import 'fixture.dart';

void main() {
  late Fixture f;
  setUp(() {
    f = Fixture();
    addTearDown(f.db.close);
  });
  test('live account views omit credentials', () async {
    final uid = await f.add();
    final view = (await f.repo.accounts.watch().first).single;
    expect(view.toString(), contains(uid));
    expect(view.toString(), isNot(contains('secret')));
    expect(view.toString(), isNot(contains('auth')));
  });
  test('Subsonic stores token auth and restores it on same-origin empty password edit', () async {
    final uid = await f.add('subsonic');
    const expected = {'mode': 'token', 't': 'token-value', 's': 'salt'};
    Future<void> check() async {
      final json = (await f.repo.accounts.live(uid)).source.configJson;
      expect(json, isNot(contains('secret')));
      expect(cloudAuth(json), expected);
    }

    await check();
    await f.repo.edit(uid, address: 'https://host/other', password: '');
    expect(f.restored, expected);
    await check();
  });
  test('origin change with empty password never connects or restores stored credentials', () async {
    for (final kind in ['webdav', 'subsonic']) {
      final uid = await f.add(kind);
      f.restored = null;
      final beforeConnects = f.connects;
      for (final target in [
        'https://other/dav',
        'https://host:8443/dav',
        'http://host/dav',
      ]) {
        expect(
          await f.repo.edit(uid, address: target, password: ''),
          isA<NeedsPassword>(),
          reason: '$kind -> $target',
        );
        expect(f.connects, beforeConnects, reason: '$kind -> $target');
        expect(f.restored, isNull, reason: '$kind -> $target');
      }
    }
  });
  test(
    'WebDAV persists the connected password and replaces it on edit',
    () async {
      final uid = await f.add();
      Future<Map<String, Object?>> auth() async =>
          cloudAuth((await f.repo.accounts.live(uid)).source.configJson);
      expect(await auth(), {'password': 'secret'});
      await f.repo.edit(uid, password: 'changed');
      expect(await auth(), {'password': 'changed'});
      expect(f.restored, isNull);
    },
  );
  test('a probe failure aborts the root edit before any writes', () async {
    final uid = await f.add();
    final before = await f.repo.accounts.live(uid);
    await addRemoteLibraryFolder(f.db, before.source.id, 'music', 'music', 1);
    f.probeError = SourceError.fromStatus(500);
    await expectLater(
      f.repo.edit(uid, address: 'https://other', password: 'changed'),
      throwsA(same(f.probeError)),
    );
    expect(await f.repo.accounts.live(uid), before);
    expect(f.stops, 0);
    expect(f.scans, 0);
  });
  test('Subsonic lifecycle only connects and keeps identity', () async {
    final uid = await f.add('subsonic');
    expect(f.selected, uid);
    expect(
      (await f.repo.add(
        'subsonic',
        'https://HOST:443/dav',
        'u',
        'new',
        'second',
      ) as AlreadyAdded).uid,
      uid,
    );
    expect(await f.repo.reAddPrefill(uid), isNull);
    await f.repo.edit(uid, displayName: 'New');
    expect(f.connects, 2);
    expect((await f.repo.accounts.live(uid)).source.name, 'New');
    await f.repo.edit(
      uid,
      address: 'https://host/other',
      username: 'other',
      password: '',
    );
    expect(f.restored, {'mode': 'token', 't': 'token-value', 's': 'salt'});
    await f.repo.edit(
      uid,
      address: 'https://other/dav',
      username: 'other',
      password: 'secret',
    );
    expect(f.touched, uid);
    await f.repo.remove(uid);
    expect(f.remaining, isEmpty);
    final deleted = (await f.repo.accounts.find(uid))!;
    expect(deleted.source.configJson, '{}');
    expect(deleted.mount.enabled, isFalse);
    final prefill = (await f.repo.reAddPrefill(uid))!;
    expect(prefill.username, 'other');
    expect(prefill.password, isNull);
    expect(prefill.address, startsWith('https://other/'));
    expect(
      (await f.repo.add(
        prefill.kind,
        prefill.address,
        prefill.username,
        'fresh',
        'Again',
      ) as Added).uid,
      uid,
    );
    final revived = await f.repo.accounts.live(uid);
    expect(revived.mount.enabled, isTrue);
    expect(cloudAuth(revived.source.configJson), {
      'mode': 'token',
      't': 'new-token',
      's': 'salt',
    });
    expect(f.connects, 5);
    expect(f.scans, 0);
    expect(f.checks, 0);
  });
  test(
    'an account added again with no library folder brings no song back',
    () async {
      final uid = await f.add();
      await f.repo.addLibraryFolder(uid, '');
      final id = (await f.repo.accounts.live(uid)).source.id;
      await addTrack(f.db, id, locator: 'a.mp3');
      await f.repo.removeLibraryFolder(uid, '');
      await f.repo.remove(uid);
      expect(await f.add(), uid);
      expect((await f.db.select(f.db.tracks).get()).map((t) => t.status), [
        TrackStatus.hidden,
      ]);
    },
  );
  test(
    'a source that does not scan moves without a look at its songs',
    () async {
      final uid = await f.add('subsonic');
      final id = (await f.repo.accounts.live(uid)).source.id;
      await addTrack(f.db, id, locator: 's1', status: TrackStatus.remote);
      final songs = await f.db.select(f.db.tracks).get();
      final result = await checkingRepository(
        f.repo,
        CancelToken(),
      ).edit(uid, address: 'https://other/dav', password: 'changed');
      expect(result, isA<Edited>());
      expect(
        (await f.repo.accounts.live(uid)).source.root,
        'https://other/dav',
      );
      expect((f.checks, f.scans), (0, 0));
      expect(await f.db.select(f.db.tracks).get(), songs);
    },
  );
  test('empty account can move but cannot overwrite another account', () async {
    final uid = await f.add();
    final other = await f.add('webdav', 'https://other/dav');
    expect(
      (await f.repo.edit(
        uid,
        address: 'https://other/dav',
        password: 'secret',
      ) as DuplicateOf).uid,
      other,
    );
    expect(f.stops, 0);
    expect(
      await f.repo.edit(uid, address: 'https://new/dav', password: 'secret'),
      isA<Edited>(),
    );
    expect(
      (await f.repo.accounts.live(uid)).source.root,
      startsWith('https://new/'),
    );
    expect(f.checks, 0);
    expect(f.scans, 0);
  });
  test(
    'unrelated root returns private prefill until one probe succeeds',
    () async {
      final uid = await f.add();
      final before = await f.repo.accounts.live(uid);
      for (var i = 0; i < 5; i++) {
        await addRemoteLibraryFolder(
          f.db,
          before.source.id,
          'music$i',
          'music$i',
          1,
        );
      }
      final result = await f.repo.edit(
        uid,
        address: 'https://host/new',
        password: '',
      ) as DifferentRoot;
      expect(result.prefill.password, 'secret');
      expect(result.prefill.toString(), isNot(contains('secret')));
      expect(await f.repo.accounts.live(uid), before);
      expect(f.stops, 0);
      expect(f.scans, 0);
      f.probes['music4'] = const ScanProbe(caps: caps);
      expect(
        await f.repo.edit(uid, address: 'https://host/new'),
        isA<Edited>(),
      );
      expect(f.checks, 10);
      expect(f.scans, 1);
      expect(
        (await f.repo.accounts.live(uid)).source.root,
        startsWith('https://host/new'),
      );
      expect(
        (await liveRemoteLibraryFolders(
          f.db,
          before.source.id,
        )).map((r) => r.updatedAt),
        everyElement(1),
      );
    },
  );
  test(
    'narrowing requires confirmation and widening restores prefix',
    () async {
      final uid = await f.add();
      final id = (await f.repo.accounts.live(uid)).source.id;
      for (final key in ['a/b', 'c']) {
        await addRemoteLibraryFolder(f.db, id, key, key, 1);
      }
      const next = 'https://host/dav/a';
      expect(
        (await f.repo.edit(
          uid,
          address: next,
        ) as NeedsFolderDecision).outsideKeys,
        {'c'},
      );
      expect(f.stops, 0);
      await f.repo.edit(uid, address: next, dropFolderKeys: {'c'});
      expect((await liveRemoteLibraryFolders(f.db, id)).single.folderKey, 'b');
      await f.repo.edit(uid, address: 'https://host/dav');
      expect(
        (await liveRemoteLibraryFolders(f.db, id)).single.folderKey,
        'a/b',
      );
      await f.repo.remove(uid);
      final scans = f.scans;
      expect(await f.add(), uid);
      expect(f.scans, scans + 1);
    },
  );
  test(
    'cancelled add or queued edit aborts before writing any database changes',
    () async {
      final addToken = CancelToken()..cancel();
      await expectLater(
        f.repo.add(
          'webdav',
          'https://cancelled.example/dav',
          'u',
          'secret',
          'Cancelled',
          cancel: addToken,
        ),
        throwsA(
          isA<SourceError>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.cancelled,
          ),
        ),
      );
      expect(await f.repo.accounts.watch().first, isEmpty);

      final uid = await f.add();
      final before = await f.repo.accounts.live(uid);
      await addRemoteLibraryFolder(
        f.db,
        before.source.id,
        'Music/Albums',
        'Music/Albums',
        1,
      );
      final gate = Completer<void>();
      final entered = Completer<void>();
      final queuedRepo = CloudAccountRepository(
        f.db,
        f.repo.connections,
        _GatedSync(f, gate.future, entered),
        f,
      );
      final editToken = CancelToken();
      var committed = false;
      final pending = queuedRepo.edit(
        uid,
        address: 'https://host/dav/Music',
        displayName: 'ShouldNotPersist',
        cancel: editToken,
        onCommit: () => committed = true,
      );
      await entered.future;
      editToken.cancel();
      gate.complete();
      await expectLater(
        pending,
        throwsA(
          isA<SourceError>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.cancelled,
          ),
        ),
      );
      expect(committed, isFalse);
      final after = await f.repo.accounts.live(uid);
      expect(after.source.root, 'https://host/dav');
      expect(after.source.name, 'Cloud');
      expect(
        (await liveRemoteLibraryFolders(
          f.db,
          before.source.id,
        )).single.folderKey,
        'Music/Albums',
      );
    },
  );
  test('the same server typed another way is the same account', () async {
    for (final kind in ['webdav', 'subsonic']) {
      final uid = await f.add(kind, 'http://nas.local');
      expect(uid, sourceUidForRemote(kind, 'u', 'http://nas.local'));
      await f.repo.remove(uid);
      expect(await f.add(kind, 'HTTP://Nas.local:80/'), uid, reason: kind);
      final row = await f.repo.accounts.live(uid);
      expect(row.source.root, 'http://nas.local', reason: kind);
    }
  });
  test('another server without a password opens nothing', () async {
    final uid = await f.add();
    final opens = f.opens;
    expect(
      await f.repo.edit(uid, address: 'https://other/dav', password: ''),
      isA<NeedsPassword>(),
    );
    expect(f.opens, opens);
  });
  test('an account of an unknown source is kept and can be removed', () async {
    for (final (index, root) in ['', 'chat-7', null].indexed) {
      final uid = 'other-$index';
      final id = await f.db
          .into(f.db.sources)
          .insert(
            SourcesCompanion.insert(
              uid: uid,
              kind: 'other',
              name: uid,
              root: Value(root),
              configJson: const Value('{"auth":{"token":"t"}}'),
              addedAt: 0,
              updatedAt: 0,
            ),
          );
      await f.db
          .into(f.db.sourceMounts)
          .insert(
            SourceMountsCompanion.insert(sourceId: Value(id), addedAt: 0),
          );
      await addTrack(f.db, id, locator: 'a');
      await addTrack(f.db, id, locator: 'b');
      expect(
        (await f.repo.accounts.watch().first).map((a) => a.uid),
        contains(uid),
      );
      final songs = (await f.db.select(f.db.tracks).get()).length;
      await f.repo.remove(uid);
      final row = await f.repo.accounts.find(uid);
      expect(row!.source.configJson, isNot(contains('auth')));
      expect((await f.db.select(f.db.tracks).get()).length, songs);
      expect(await f.repo.reAddPrefill(uid), isNull);
    }
  });
  test('credential decoding fails closed and options omit credentials', () {
    expect(
      cloudOptions(cloudConfig('{"path_style":"a"}', {'password': 'secret'})),
      {'path_style': 'a'},
    );
    for (final json in ['{', '{}', '{"auth":4}', '{"auth":{}}']) {
      expect(
        () => cloudAuth(json),
        throwsA(
          isA<SourceError>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.authFailed,
          ),
        ),
      );
    }
  });
}

class _GatedSync implements AccountSync {
  _GatedSync(this.delegate, this.gate, this.entered);
  final AccountSync delegate;
  final Future<void> gate;
  final Completer<void> entered;

  @override
  Future<T> exclusive<T>(String uid, Future<T> Function() change) async {
    if (!entered.isCompleted) entered.complete();
    await gate;
    return delegate.exclusive(uid, change);
  }

  @override
  void clearAuthFailed(String uid) => delegate.clearAuthFailed(uid);

  @override
  void requestFull(String uid, {Set<String>? keys}) =>
      delegate.requestFull(uid, keys: keys);
}
