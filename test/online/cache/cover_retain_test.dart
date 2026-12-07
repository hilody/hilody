import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show UpdateKind, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/cover_files.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/online/data/cache/cover_names.dart';
import 'package:kanaru/src/online/data/cache/cover_retain.dart';
import 'package:kanaru/src/online/data/cache/disk_lru.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';

import '../../support/async_settle.dart';
import '../tracks/tracks_test_support.dart';
import 'cover_cache_support.dart';
import 'held_file_ops.dart';

void main() {
  final rig = CoverCacheRig()..install();
  late HeldFileOps ops;

  setUp(() => ops = HeldFileOps());
  // Runs before the rig's own tear down: no trim may wait on a closed gate.
  tearDown(() => ops.openAll());

  RemoteCoverFiles files(RemoteCoverResult r) => r as RemoteCoverFiles;

  String itemOf(String itemId) => remoteCoverItemKey(rig.ref(itemId));

  /// Item keys of the covers in [group] on disk.
  Set<String> itemsIn(String group) => {
    for (final n in rig.onDisk()[group] ?? const <String>[])
      if (parseCoverFileName(n) != null) parseCoverFileName(n)!.itemKey,
  };

  /// Waits until the folder holds nothing but cover files (a finished
  /// download removes its temp folder).
  Future<void> noTempLeft(String group) => until(
    () => (rig.onDisk()[group] ?? const <String>[]).every(
      (n) => parseCoverFileName(n) != null,
    ),
    what: 'the temp folder to go',
  );

  /// Fetches the cover of a card; [seed] makes the bytes (and key) differ.
  Future<RemoteCoverFiles> store(String itemId, {int seed = 1}) async {
    rig.up.put('/c$seed.jpg', jpegBytes(600, seed));
    return files(await rig.fetch(rig.ref(itemId, path: '/c$seed.jpg')));
  }

  /// Waits until the cache saw the plugin leave and its folder work ended.
  Future<void> settleRemoval() async {
    await until(
      () => rig.cache.groupOf(rig.installId).isEmpty,
      what: 'the drop',
    );
    await rig.cache.whenIdle();
  }

  /// Waits until the cache sees the plugin live again.
  Future<void> seen() => until(
    () => rig.cache.groupOf(rig.installId).isNotEmpty,
    what: 'the plugin to be live',
  );

  Future<void> remove() async {
    await rig.cache.whenIdle(); // the cache has seen the plugin
    await rig.rows.remove(rig.installId);
    await settleRemoval();
  }

  Future<void> restart({HeldFileOps? fileOps, int? sealedCap}) async {
    await rig.cache.close();
    rig.start(
      fileOps: fileOps ?? ops,
      sealedCapBytes: sealedCap ?? 100 * 1024 * 1024,
    );
  }

  List<RemoteCoverChange> listen() {
    final seen = <RemoteCoverChange>[];
    rig.cache.changes.listen(seen.add);
    return seen;
  }

  group('removal', () {
    test('keeps the covers of saved songs and deletes the ones seen only '
        'while browsing', () async {
      rig.start(fileOps: ops);
      await rig.saveSong('saved');
      await store('saved');
      await store('browsed', seed: 2);
      final group = rig.liveGroup;
      expect(itemsIn(group), {itemOf('saved'), itemOf('browsed')});

      await remove();

      expect(itemsIn(group), {itemOf('saved')});
      final before = rig.up.requests.length;
      final song = await rig.fetch(rig.songRef('saved', path: '/c1.jpg'));
      expect(song, isA<RemoteCoverFiles>());
      expect(rig.up.requests.length, before);
    });

    test('a download that lands after the removal leaves the kept covers '
        'alone', () async {
      rig.start(fileOps: ops);
      await rig.saveSong('saved');
      await store('saved');
      final reached = Completer<void>();
      final release = ops.gate();
      ops.before = (op, path) async {
        if (op == 'rename' && path.contains(itemOf('late'))) {
          if (path.contains('thumb')) {
            reached.complete();
            await release.passed;
          }
        }
      };
      rig.up.put('/late.jpg', jpegBytes(600, 5));
      final load = rig.cache.load(rig.ref('late', path: '/late.jpg'));
      await reached.future;

      await remove();
      release.open();
      expect(await load.result, isA<RemoteCoverNone>());
      await rig.cache.whenIdle();
      await noTempLeft(rig.liveGroup);

      expect(itemsIn(rig.liveGroup), {itemOf('saved')});
      expect(
        await rig.fetch(rig.songRef('saved', path: '/c1.jpg')),
        isA<RemoteCoverFiles>(),
      );
      load.release();
    });

    test('says so once, also when nothing was deleted', () async {
      rig.start(fileOps: ops);
      final seen = listen();
      final group = rig.liveGroup;

      await remove();
      await pumpEventQueue();

      expect(
        seen.whereType<CoverPurged>().where((p) => p.group == group),
        hasLength(1),
      );
    });

    test(
      'a song whose source is not live gets no request and no memory',
      () async {
        rig.start(fileOps: ops);
        await rig.saveSong('saved');
        await store('saved');
        await remove();
        final before = rig.up.requests.length;
        final locks = rig.lockCalls;

        final missing = await rig.fetch(
          rig.songRef('never-cached', path: '/c9.jpg'),
        );
        final otherAccount = await rig.fetch(
          rig.songRef('saved', account: 'install:99', path: '/c1.jpg'),
        );

        expect(missing, isA<RemoteCoverNone>());
        expect((missing as RemoteCoverNone).retryAt, isNull);
        expect(otherAccount, isA<RemoteCoverNone>());
        expect(rig.up.requests.length, before);
        expect(rig.lockCalls, locks);
      },
    );

    test('a failed library query deletes nothing', () async {
      rig.start(fileOps: ops);
      await rig.saveSong('saved');
      await store('saved');
      await store('browsed', seed: 2);
      await rig.db.customStatement('ALTER TABLE sources RENAME TO sources_x');

      await remove();

      expect(itemsIn(rig.liveGroup), {itemOf('saved'), itemOf('browsed')});
      await rig.db.customStatement('ALTER TABLE sources_x RENAME TO sources');
    });

    test('the sealed cap drops the oldest kept cover that is not held, a '
        'held one stays', () async {
      rig.start(fileOps: ops, sealedCapBytes: 3000);
      await rig.saveSong('a');
      await store('a');
      // The oldest cover has a load that stays open while the trim runs.
      final held = rig.cache.load(rig.songRef('a', path: '/c1.jpg'));
      await held.result;
      for (final (i, id) in ['b', 'c'].indexed) {
        rig.clock.advance(const Duration(seconds: 1));
        await rig.saveSong(id);
        await store(id, seed: i + 2);
      }

      await remove();

      expect(itemsIn(rig.liveGroup), {itemOf('a'), itemOf('c')});
      held.release();
    });
  });

  group('start', () {
    test('trims a plugin that was removed while the app was closed', () async {
      rig.start(fileOps: ops);
      await rig.saveSong('saved');
      await store('saved');
      await store('browsed', seed: 2);
      final group = rig.liveGroup;
      await rig.cache.close();
      await rig.rows.remove(rig.installId);
      expect(itemsIn(group), hasLength(2));

      rig.start(fileOps: ops);
      await rig.cache.whenIdle();

      expect(itemsIn(group), {itemOf('saved')});
      final song = await rig.fetch(rig.songRef('saved'));
      expect(song, isA<RemoteCoverFiles>());
    });

    test(
      'a song whose row is gone loses its cover at the next start',
      () async {
        rig.start(fileOps: ops);
        await rig.saveSong('stays');
        await rig.saveSong('goes');
        await store('stays');
        await store('goes', seed: 2);
        final group = rig.liveGroup;
        await remove();
        expect(itemsIn(group), hasLength(2));
        await rig.dropSong('goes');

        await restart();
        await rig.cache.whenIdle();

        expect(itemsIn(group), {itemOf('stays')});
      },
    );

    test('a failed library query deletes nothing, no sweep either', () async {
      rig.start(fileOps: ops);
      await rig.saveSong('saved');
      await store('saved');
      await store('browsed', seed: 2);
      final group = rig.liveGroup;
      final ghost = coverGroupName('ghost-install', null);
      final ghostDir = Directory('${rig.root.path}/$ghost')..createSync();
      for (final size in CoverSize.values) {
        final name = coverFileName(
          itemOf('x'),
          'ab/0123456789abcdef0123456789abcdef',
          size,
        );
        File('${ghostDir.path}/$name').writeAsBytesSync([1]);
      }
      await rig.cache.close();
      await rig.rows.remove(rig.installId);
      await rig.db.customStatement('ALTER TABLE sources RENAME TO sources_x');

      rig.start(fileOps: ops);
      await rig.cache.whenIdle();

      expect(itemsIn(group), {itemOf('saved'), itemOf('browsed')});
      expect(rig.onDisk().keys, containsAll([group, ghost]));
      await rig.db.customStatement('ALTER TABLE sources_x RENAME TO sources');
    });

    test('a folder nothing owns is swept', () async {
      rig.start(fileOps: ops);
      await store('browsed');
      final group = rig.liveGroup;
      await rig.cache.close();
      await rig.rows.remove(rig.installId);

      rig.start(fileOps: ops);
      await rig.cache.whenIdle();

      expect(rig.onDisk().containsKey(group), isFalse);
    });

    test(
      'a plugin installed while the start work runs keeps its folder',
      () async {
        rig.start(fileOps: ops);
        final repoId = rig.installId;
        final repoItem = itemOf('repo-browsed');
        await store('repo-browsed');
        final repoGroup = rig.liveGroup;
        rig.row = await rig.installRow(
          source: const PluginSource.file('a.zip'),
          id: fileId('Audius'),
        );
        await rig.saveSong('file-saved');
        await store('file-saved', seed: 2);
        await store('file-browsed', seed: 3);
        final fileId_ = rig.installId;
        await rig.cache.close();
        await rig.rows.remove(repoId);
        await rig.rows.remove(fileId_);
        final reached = Completer<void>();
        final release = ops.gate();
        ops.before = (op, path) async {
          if (op == 'delete' && !reached.isCompleted) {
            reached.complete();
            await release.passed;
          }
        };

        rig.start(fileOps: ops);
        await reached.future;
        await rig.installRow(id: repoId);
        release.open();
        await rig.cache.whenIdle();

        expect(itemsIn(repoGroup), {repoItem});
      },
    );
  });

  group('repository reinstall', () {
    test('in the same run the covers are there again, with no request and '
        'without a link', () async {
      rig.start(fileOps: ops);
      await rig.saveSong('saved');
      await store('saved');
      await remove();
      final before = rig.up.requests.length;

      rig.row = await rig.installRow();
      await seen();
      final song = await rig.fetch(rig.songRef('saved'));

      expect(song, isA<RemoteCoverFiles>());
      expect(rig.up.requests.length, before);
      // The folder takes new covers again.
      await store('fresh', seed: 3);
      expect(itemsIn(rig.liveGroup), {itemOf('saved'), itemOf('fresh')});
    });

    test('after a restart too', () async {
      rig.start(fileOps: ops);
      await rig.saveSong('saved');
      await store('saved');
      await remove();
      rig.row = await rig.installRow();
      final before = rig.up.requests.length;

      await restart();
      final song = await rig.fetch(rig.songRef('saved'));

      expect(song, isA<RemoteCoverFiles>());
      expect(rig.up.requests.length, before);
    });

    test('removed and installed again in one snapshot seals nothing', () async {
      rig.start(fileOps: ops);
      await store('browsed');
      rig.up.holds['/slow'] = Completer<void>();
      rig.up.put('/slow', jpegBytes());
      final load = rig.cache.load(rig.ref('s', path: '/slow'));
      await until(() => rig.up.hits('/slow') > 0, what: 'the request');

      final seen = listen();
      final group = rig.liveGroup;
      await rig.rows.transaction(() async {
        await rig.rows.remove(rig.installId);
        rig.row = await rig.installRow();
      });
      expect(await load.result, isA<RemoteCoverNone>());
      await rig.cache.whenIdle();
      await pumpEventQueue();
      expect(
        seen.whereType<CoverPurged>().where((p) => p.group == group),
        hasLength(1),
        reason: 'the cancelled load asks again',
      );
      rig.up.holds['/slow']!.complete();
      load.release();
      await rig.cache.whenIdle();

      expect(itemsIn(rig.liveGroup), {itemOf('browsed')});
      await store('later', seed: 4);
      expect(itemsIn(rig.liveGroup), contains(itemOf('later')));
    });

    test(
      'a reinstall during the trim stops it after the pair in hand',
      () async {
        rig.start(fileOps: ops);
        await rig.saveSong('saved');
        await store('saved');
        await store('b', seed: 2);
        await store('c', seed: 3);
        final reached = Completer<String>();
        final release = ops.gate();
        ops.before = (op, path) async {
          if (op == 'delete' && !reached.isCompleted) {
            reached.complete(path);
            await release.passed;
          }
        };
        await rig.rows.remove(rig.installId);
        final heldPath = await reached.future;

        rig.row = await rig.installRow();
        await seen();
        // A load of the live plugin waits for the running trim.
        rig.up.put('/c5.jpg', jpegBytes(600, 5));
        final waiting = rig.cache.load(rig.ref('new', path: '/c5.jpg'));
        var answered = false;
        unawaited(waiting.result.then((_) => answered = true));
        await pumpEventQueue();
        expect(answered, isFalse);
        release.open();
        expect(await waiting.result, isA<RemoteCoverFiles>());
        waiting.release();
        await rig.cache.whenIdle();

        // The pair being deleted when the plugin came back goes; the other
        // browsing cover stays, with the saved one and the new one.
        final heldItem = parseCoverFileName(heldPath.split('/').last)!.itemKey;
        final other = {itemOf('b'), itemOf('c')}..remove(heldItem);
        expect(itemsIn(rig.liveGroup), {
          itemOf('saved'),
          itemOf('new'),
          ...other,
        });
      },
    );

    test(
      'the start does not wait for the trimming of a sealed folder',
      () async {
        rig.start(fileOps: ops);
        await rig.saveSong('saved');
        await store('saved');
        await store('browsed', seed: 2);
        await rig.cache.close();
        await rig.rows.remove(rig.installId);
        rig.row = await rig.installRow(
          source: const PluginSource.file('a.zip'),
          id: fileId('Audius'),
        );
        final reached = Completer<void>();
        final release = ops.gate();
        ops.before = (op, path) async {
          if (op == 'delete' && !reached.isCompleted) {
            reached.complete();
            await release.passed;
          }
        };
        rig.start(fileOps: ops);

        // A new plugin install has a cover before the old folder is trimmed.
        final fresh = await store('fresh', seed: 6);
        expect(File(fresh.thumbPath).existsSync(), isTrue);
        await reached.future;
        release.open();
        await rig.cache.whenIdle();
      },
    );
  });

  group('file install', () {
    PluginSource file(String name) => PluginSource.file(name);

    test(
      'a reinstall and a restart keep the covers of the old songs',
      () async {
        rig.row = await rig.installRow(
          source: file('a.zip'),
          id: fileId('Audius'),
        );
        rig.start(fileOps: ops);
        final oldAccount = rig.account;
        await rig.saveSong('song');
        await store('song');
        final oldGroup = rig.liveGroup;
        await remove();

        rig.row = await rig.installRow(
          source: file('a.zip'),
          id: fileId('Audius'),
        );
        expect(rig.account, isNot(oldAccount));
        final before = rig.up.requests.length;
        final old = await rig.fetch(rig.songRef('song', account: oldAccount));
        expect(old, isA<RemoteCoverFiles>());

        await restart();
        await rig.cache.whenIdle();
        final again = await rig.fetch(rig.songRef('song', account: oldAccount));

        expect(again, isA<RemoteCoverFiles>());
        expect(itemsIn(oldGroup), {itemOf('song')});
        expect(rig.up.requests.length, before);
      },
    );

    test('a second package with the same name, author and item id never '
        'lends its picture to the old song', () async {
      rig.row = await rig.installRow(
        source: file('a.zip'),
        id: fileId('Audius'),
      );
      rig.start(fileOps: ops);
      final oldAccount = rig.account;
      await rig.saveSong('song');
      final oldFiles = await store('song', seed: 1);
      await remove();

      rig.row = await rig.installRow(
        source: file('b.zip'),
        id: fileId('Audius'),
      );
      await seen();
      final card = await store('song', seed: 7);
      final requests = rig.up.requests.length;
      final old = files(
        await rig.fetch(
          rig.songRef('song', account: oldAccount, path: '/c9.jpg'),
        ),
      );
      expect(rig.up.requests.length, requests, reason: 'read only');

      expect(old.coverKey, oldFiles.coverKey);
      expect(card.coverKey, isNot(oldFiles.coverKey));
      expect(old.thumbPath, isNot(card.thumbPath));
      expect(File(old.thumbPath).readAsBytesSync(), jpegBytes(600, 1));
    });

    test(
      'a card without account and a song with it share the live folder',
      () async {
        rig.row = await rig.installRow(
          source: file('a.zip'),
          id: fileId('Audius'),
        );
        rig.start(fileOps: ops);
        await rig.saveSong('song');
        rig.up.put('/c1.jpg', jpegBytes(600, 1));

        final both = await Future.wait([
          rig.fetch(rig.ref('song', path: '/c1.jpg')),
          rig.fetch(rig.songRef('song', account: rig.account, path: '/c1.jpg')),
        ]);

        expect(files(both[0]).coverKey, files(both[1]).coverKey);
        expect(itemsIn(rig.liveGroup), {itemOf('song')});
        expect(
          await rig.fetch(rig.songRef('song', account: rig.account)),
          isA<RemoteCoverFiles>(),
        );
      },
    );
  });

  group('unreadable manifest', () {
    Future<void> setManifest(String json) async {
      await rig.db.customUpdate(
        'UPDATE plugins SET manifest_json = ?, updated_at = updated_at + 1 '
        'WHERE install_id = ?',
        variables: [Variable<String>(json), Variable<String>(rig.installId)],
        updates: {rig.db.plugins},
        updateKind: UpdateKind.update,
      );
    }

    test(
      'at start the folder stays whole, and a repair needs no restart',
      () async {
        rig.start(fileOps: ops);
        await rig.saveSong('saved');
        await store('saved');
        await store('browsed', seed: 2);
        final good = rig.row.manifestJson;
        final group = rig.liveGroup;
        await rig.cache.close();
        await setManifest('{');

        rig.start(fileOps: ops);
        await rig.cache.whenIdle();
        expect(rig.cache.groupOf(rig.installId), isEmpty);
        expect(itemsIn(group), {itemOf('saved'), itemOf('browsed')});
        expect(await rig.fetch(rig.songRef('saved')), isA<RemoteCoverFiles>());

        await setManifest(good);
        await until(
          () => rig.cache.groupOf(rig.installId).isNotEmpty,
          what: 'the repaired plugin',
        );
        await store('fresh', seed: 3);
        expect(itemsIn(group), contains(itemOf('fresh')));
        expect(itemsIn(group), contains(itemOf('browsed')));
      },
    );

    test(
      'a manifest that stops parsing while running deletes nothing',
      () async {
        rig.start(fileOps: ops);
        await rig.saveSong('saved');
        await store('saved');
        await store('browsed', seed: 2);
        final good = rig.row.manifestJson;
        final group = rig.liveGroup;

        await setManifest('{');
        await settleRemoval();
        expect(itemsIn(group), {itemOf('saved'), itemOf('browsed')});

        await setManifest(good);
        await until(
          () => rig.cache.groupOf(rig.installId).isNotEmpty,
          what: 'the repaired plugin',
        );
        await store('fresh', seed: 3);
        expect(itemsIn(group), contains(itemOf('fresh')));
      },
    );
  });

  test(
    'opening a folder waits for the trim running on it, then reopens it',
    () async {
      rig.start(fileOps: ops);
      await rig.saveSong('saved');
      await store('saved');
      await store('browsed', seed: 2);
      final group = rig.liveGroup;
      await rig.cache.close();
      await rig.rows.remove(rig.installId);
      final lru = DiskLru(root: rig.root, capBytes: 1 << 20, files: ops);
      final retain = CoverRetain(
        lru: lru,
        rows: rig.rows,
        db: rig.db,
        emit: (_) {},
        isClosed: () => false,
      );
      final reached = Completer<void>();
      final release = ops.gate();
      ops.before = (op, path) async {
        if (op == 'delete' && !reached.isCompleted) {
          reached.complete();
          await release.passed;
        }
      };
      retain.seal(group);
      unawaited(retain.afterDrop(group, rig.installId, rig.account));
      await reached.future;
      rig.row = await rig.installRow();

      var opened = false;
      unawaited(
        retain
            .open(group, rig.installId, rig.account)
            .then((_) => opened = true),
      );
      await pumpEventQueue();
      expect(opened, isFalse, reason: 'the trim still holds the folder');
      release.open();
      await retain.whenIdle();

      expect(opened, isTrue);
      expect(lru.needsReopen(group), isFalse);
      // The trim stopped at once: the pair it held when the plugin came back
      // is the only one lost.
      expect(itemsIn(group), {itemOf('saved')});
    },
  );

  group('a newer removal while the live check is read', () {
    Future<(CoverRetain, DiskLru)> standalone() async {
      rig.start(fileOps: ops);
      await rig.saveSong('saved');
      await store('saved');
      await rig.cache.close();
      await rig.rows.remove(rig.installId);
      final lru = DiskLru(root: rig.root, capBytes: 1 << 20, files: ops);
      final retain = CoverRetain(
        lru: lru,
        rows: rig.rows,
        db: rig.db,
        emit: (_) {},
        isClosed: () => false,
      );
      return (retain, lru);
    }

    test('does not reopen the folder in open', () async {
      final (retain, lru) = await standalone();
      final group = rig.liveGroup;
      retain.seal(group);
      rig.row = await rig.installRow();
      final reached = Completer<void>();
      final release = ops.gate();
      rig.rows.beforeLiveById = () async {
        rig.rows.beforeLiveById = null;
        reached.complete();
        await release.passed;
      };

      final opening = retain.open(group, rig.installId, rig.account);
      await reached.future;
      retain.seal(group); // a newer removal
      release.open();
      await opening;

      expect(lru.needsReopen(group), isTrue);
    });

    test('does not reopen the folder in the trim', () async {
      final (retain, lru) = await standalone();
      final group = rig.liveGroup;
      retain.seal(group);
      rig.row = await rig.installRow();
      final reached = Completer<void>();
      final release = ops.gate();
      rig.rows.beforeLiveById = () async {
        rig.rows.beforeLiveById = null;
        reached.complete();
        await release.passed;
      };

      final trimming = retain.afterDrop(group, rig.installId, rig.account);
      await reached.future;
      retain.seal(group);
      release.open();
      await trimming;

      expect(lru.needsReopen(group), isTrue);
    });
  });

  test('closing while a trim waits on a file ends quietly', () async {
    rig.start(fileOps: ops);
    await rig.saveSong('saved');
    await store('saved');
    await store('browsed', seed: 2);
    final reached = Completer<void>();
    final release = ops.gate();
    ops.before = (op, path) async {
      if (op == 'delete' && !reached.isCompleted) {
        reached.complete();
        await release.passed;
      }
    };
    await rig.rows.remove(rig.installId);
    await reached.future;

    final closing = rig.cache.close();
    release.open();
    await closing;

    // The pair in hand was finished, nothing else was touched.
    expect(itemsIn(rig.liveGroup), {itemOf('saved')});
    expect(rig.cache.load(rig.ref('x')), isA<RemoteCoverLoad>());
  });
}
