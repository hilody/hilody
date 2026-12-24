import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/scan/native_failure.dart';
import 'package:hilody/src/media/domain/remote_covers.dart';
import 'package:hilody/src/online/data/cache/cover_names.dart';

import '../../support/async_settle.dart';
import 'cover_cache_support.dart';

void main() {
  final rig = CoverCacheRig()..install();

  const minute = Duration(seconds: 60);

  Future<void> holdRequest(String path) async {
    rig.up.put(path, jpegBytes());
    rig.up.holds[path] = Completer<void>();
  }

  void letGo(String path) => rig.up.holds[path]?.complete();

  Future<void> reached(String path) =>
      until(() => rig.up.hits(path) > 0, what: 'a request for $path');

  RemoteCoverFiles files(RemoteCoverResult r) => r as RemoteCoverFiles;
  DateTime? retryOf(RemoteCoverResult r) => (r as RemoteCoverNone).retryAt;

  List<RemoteCoverChange> listen() {
    final seen = <RemoteCoverChange>[];
    rig.cache.changes.listen(seen.add);
    return seen;
  }

  test(
    'a load made right after start waits for the snapshot, then stores',
    () async {
      rig.start();
      final seen = listen();
      rig.up.put('/c.jpg', jpegBytes());
      final r = rig.ref('song-1');

      final result = files(await rig.fetch(r));

      expect(File(result.thumbPath).existsSync(), isTrue);
      expect(File(result.fullPath).existsSync(), isTrue);
      final group = rig.cache.groupOf(rig.installId);
      expect(group, isNotEmpty);
      final names = rig.onDisk()[group]!..sort();
      expect(names, hasLength(2));
      expect(names.map((n) => parseCoverFileName(n)!.itemKey).toSet(), {
        remoteCoverItemKey(r),
      });
      await pumpEventQueue();
      expect(seen.whereType<CoverStored>().map((c) => c.itemKey), [
        remoteCoverItemKey(r),
      ]);
    },
  );

  test('a cached cover is a hit with no request and no lock check', () async {
    rig.start();
    rig.up.put('/c.jpg', jpegBytes());
    final first = files(await rig.fetch(rig.ref('song-1')));
    final lockChecks = rig.lockCalls;
    final second = files(await rig.fetch(rig.ref('song-1', path: null)));
    expect(second, first);
    expect(first.coverKey, _keyOfBytes(jpegBytes()));
    expect(second.coverKey, first.coverKey);
    expect(rig.up.hits('/c.jpg'), 1);
    expect(rig.lockCalls, lockChecks);
  });

  group('allowed hosts', () {
    test('a host the plugin did not declare gets no request', () async {
      rig.start();
      final r = await rig.fetch(rig.ref('s', host: 'evil.example.org'));
      expect(r, isA<RemoteCoverNone>());
      expect(retryOf(r), isNull);
      expect(rig.up.requests, isEmpty);
      expect(rig.onDisk(), isEmpty);
    });

    test('a redirect that leaves https stores nothing', () async {
      rig.start();
      rig.up.answer('/c.jpg', 302, {'location': 'http://cdn.example.test/x'});
      final r = await rig.fetch(rig.ref('s'));
      expect(retryOf(r), isNull);
      expect(rig.importer.calls, 0);
      expect(rig.onDisk(), isEmpty);
    });
  });

  group('removed plugin', () {
    test(
      'its folder is deleted, Purged is emitted, nothing more is fetched',
      () async {
        rig.start();
        final seen = listen();
        rig.up.put('/c.jpg', jpegBytes());
        await rig.fetch(rig.ref('s1'));
        final group = rig.cache.groupOf(rig.installId);
        expect(rig.onDisk().keys, [group]);

        await rig.rows.remove(rig.installId);
        await until(() => rig.onDisk().isEmpty, what: 'the folder to go');

        await until(
          () => seen.whereType<CoverPurged>().any((p) => p.group == group),
          what: 'a purge event',
        );
        final before = rig.up.requests.length;
        final result = await rig.fetch(rig.ref('s2'));
        expect(result, isA<RemoteCoverNone>());
        expect(rig.up.requests.length, before);
        expect(rig.cache.groupOf(rig.installId), '');
      },
    );

    test('a load in flight ends with none and stores nothing', () async {
      rig.start();
      await holdRequest('/slow');
      final load = rig.cache.load(rig.ref('s', path: '/slow'));
      await reached('/slow');

      await rig.rows.remove(rig.installId);
      final result = await load.result;
      letGo('/slow');

      expect(result, isA<RemoteCoverNone>());
      expect(rig.importer.calls, 0);
      await until(() => rig.onDisk().isEmpty, what: 'no folder');
      load.release();
    });

    test('a queued load is cancelled and never fetched', () async {
      rig.start(maxRunning: 1);
      await holdRequest('/slow');
      rig.up.put('/queued', jpegBytes());
      final running = rig.cache.load(rig.ref('a', path: '/slow'));
      await reached('/slow');
      final queued = rig.cache.load(rig.ref('b', path: '/queued'));

      await rig.rows.remove(rig.installId);
      expect(await queued.result, isA<RemoteCoverNone>());
      expect(await running.result, isA<RemoteCoverNone>());
      letGo('/slow');
      await rig.up.settledSockets();

      expect(rig.up.hits('/queued'), 0);
      running.release();
      queued.release();
    });

    test(
      'reinstalling with no saved song starts with an empty folder',
      () async {
        rig.start();
        rig.up.put('/c.jpg', jpegBytes());
        await rig.fetch(rig.ref('s'));
        final group = rig.cache.groupOf(rig.installId);

        await rig.rows.transaction(() async {
          await rig.rows.remove(rig.installId);
          rig.row = await rig.installRow();
        });
        await rig.rows.remove(rig.installId);
        await until(
          () => rig.cache.groupOf(rig.installId).isEmpty,
          what: 'drop',
        );
        await rig.cache.whenIdle();
        expect(rig.onDisk().containsKey(group), isFalse);

        rig.row = await rig.installRow();
        await until(
          () => rig.cache.groupOf(rig.installId).isNotEmpty,
          what: 'the plugin to be live',
        );
        await rig.fetch(rig.ref('s'));
        expect(rig.up.hits('/c.jpg'), 2);
        expect(rig.onDisk().keys, [group]);
      },
    );

    test('a repository plugin replaced while the app was closed keeps its '
        'folder: same source, same covers', () async {
      rig.start();
      rig.up.put('/c.jpg', jpegBytes());
      await rig.fetch(rig.ref('s'));
      final group = rig.cache.groupOf(rig.installId);
      await rig.cache.close();

      await rig.rows.remove(rig.installId);
      rig.row = await rig.installRow();
      rig.start();
      final result = await rig.fetch(rig.ref('s'));

      expect(result, isA<RemoteCoverFiles>());
      expect(rig.up.hits('/c.jpg'), 1);
      expect(rig.cache.groupOf(rig.installId), group);
      expect(rig.onDisk().keys, [group]);
    });

    test(
      'a folder of a plugin removed while the app was closed is swept',
      () async {
        rig.start();
        rig.up.put('/c.jpg', jpegBytes());
        await rig.fetch(rig.ref('s'));
        await rig.cache.close();
        await rig.rows.remove(rig.installId);

        rig.start();
        await until(() => rig.onDisk().isEmpty, what: 'the sweep');
      },
    );
  });

  group('lock', () {
    test('a locked install is not fetched, and asked again later', () async {
      rig.start();
      rig.locked.add(rig.installId);
      rig.up.put('/c.jpg', jpegBytes());
      final r = await rig.fetch(rig.ref('s'));
      expect(retryOf(r), rig.clock.now().add(minute));
      expect(rig.up.requests, isEmpty);
    });

    test('a cover cached before the lock is still shown', () async {
      rig.start();
      rig.up.put('/c.jpg', jpegBytes());
      final first = await rig.fetch(rig.ref('s'));
      rig.locked.add(rig.installId);
      rig.clock.advance(const Duration(seconds: 5));
      expect(await rig.fetch(rig.ref('s')), first);
    });

    test('a lock check that fails blocks the fetch (fails closed)', () async {
      rig.start();
      rig.lockThrows = true;
      rig.up.put('/c.jpg', jpegBytes());
      final r = await rig.fetch(rig.ref('s'));
      expect(retryOf(r), isNotNull);
      expect(rig.up.requests, isEmpty);
    });

    test(
      'the lock turning on while a job waits for a slot stops its fetch',
      () async {
        rig.start(maxRunning: 1);
        await holdRequest('/slow');
        rig.up.put('/second', jpegBytes());
        final first = rig.cache.load(rig.ref('a', path: '/slow'));
        await reached('/slow');
        final second = rig.cache.load(rig.ref('b', path: '/second'));
        await pumpEventQueue();

        rig.locked.add(rig.installId);
        rig.clock.advance(const Duration(seconds: 5));
        letGo('/slow');
        await first.result;
        final result = await second.result;

        expect(retryOf(result), isNotNull);
        expect(rig.up.hits('/second'), 0);
        first.release();
        second.release();
      },
    );
  });

  group('jobs', () {
    test('two loads of one item share one fetch', () async {
      rig.start();
      rig.up.put('/c.jpg', jpegBytes());
      final a = rig.cache.load(rig.ref('s'));
      final b = rig.cache.load(rig.ref('s'));
      expect(await a.result, await b.result);
      expect(rig.up.hits('/c.jpg'), 1);
      a.release();
      b.release();
    });

    test(
      'a load without a link joined by one with a link still fetches',
      () async {
        rig.start();
        rig.up.put('/c.jpg', jpegBytes());
        final bare = rig.cache.load(rig.ref('s', path: null));
        final withLink = rig.cache.load(rig.ref('s'));
        expect(await bare.result, isA<RemoteCoverFiles>());
        expect(await withLink.result, isA<RemoteCoverFiles>());
        expect(rig.up.hits('/c.jpg'), 1);
      },
    );

    test('a load without a link and nothing cached is none for good', () async {
      rig.start();
      final r = await rig.fetch(rig.ref('s', path: null));
      expect(retryOf(r), isNull);
      expect(rig.up.requests, isEmpty);
    });

    test('a load released before its turn is never fetched', () async {
      rig.start(maxRunning: 1);
      await holdRequest('/slow');
      rig.up.put('/waiting', jpegBytes());
      final running = rig.cache.load(rig.ref('a', path: '/slow'));
      await reached('/slow');
      final waiting = rig.cache.load(rig.ref('b', path: '/waiting'));
      await pumpEventQueue();

      waiting.release();
      expect(await waiting.result, isA<RemoteCoverNone>());
      letGo('/slow');
      await running.result;
      await pumpEventQueue();

      expect(rig.up.hits('/waiting'), 0);
      running.release();
    });

    test('the last release in the middle of a fetch cancels it', () async {
      rig.start();
      await holdRequest('/slow');
      final first = rig.cache.load(rig.ref('s', path: '/slow'));
      final second = rig.cache.load(rig.ref('s', path: '/slow'));
      await reached('/slow');

      first.release();
      await pumpEventQueue();
      var done = false;
      unawaited(second.result.then((_) => done = true));
      await pumpEventQueue();
      expect(done, isFalse, reason: 'one holder is left');

      second.release();
      expect(await second.result, isA<RemoteCoverNone>());
      letGo('/slow');
      expect(await rig.up.settledSockets(), 0);
      expect(rig.importer.calls, 0);
      expect(rig.onDisk(), isEmpty);
    });

    test(
      'release then load of the same item starts a fresh job that completes',
      () async {
        rig.start();
        rig.up.put('/c.jpg', jpegBytes());
        final stale = rig.cache.load(rig.ref('s'));
        stale.release();
        final fresh = rig.cache.load(rig.ref('s'));
        expect(await fresh.result, isA<RemoteCoverFiles>());
        expect(await stale.result, isA<RemoteCoverNone>());
        fresh.release();
      },
    );

    test('an urgent load is served before ordinary waiting ones', () async {
      rig.start(maxRunning: 1);
      await holdRequest('/slow');
      for (final p in ['/n1', '/n2', '/n3', '/urgent']) {
        rig.up.put(p, jpegBytes(300, p.length));
      }
      final running = rig.cache.load(rig.ref('a', path: '/slow'));
      await reached('/slow');
      final loads = [
        for (final p in ['/n1', '/n2', '/n3'])
          rig.cache.load(rig.ref(p, path: p)),
        rig.cache.load(rig.ref('u', path: '/urgent'), urgent: true),
      ];
      await pumpEventQueue();

      letGo('/slow');
      await running.result;
      for (final l in loads) {
        await l.result;
      }

      final order = [
        for (final r in rig.up.requests)
          if (r.path != '/slow') r.path,
      ];
      expect(order.first, '/urgent');
      expect(order.toSet(), {'/urgent', '/n1', '/n2', '/n3'});
    });
  });

  group('failures', () {
    test('a missing cover is remembered for the run, per link', () async {
      rig.start();
      final r = rig.ref('s', path: '/gone.jpg');
      expect(retryOf(await rig.fetch(r)), isNull);
      expect(retryOf(await rig.fetch(r)), isNull);
      expect(rig.up.hits('/gone.jpg'), 1);

      rig.up.put('/c.jpg', jpegBytes());
      expect(await rig.fetch(rig.ref('s')), isA<RemoteCoverFiles>());
    });

    test(
      'a temporary failure is retried after the pause, not before',
      () async {
        rig.start();
        rig.up.put('/c.jpg', jpegBytes());
        rig.up.failures['/c.jpg'] = [503];
        final first = await rig.fetch(rig.ref('s'));
        expect(retryOf(first), rig.clock.now().add(minute));

        expect(await rig.fetch(rig.ref('s')), isA<RemoteCoverNone>());
        expect(rig.up.hits('/c.jpg'), 1, reason: 'still inside the pause');

        rig.clock.advance(const Duration(seconds: 61));
        expect(await rig.fetch(rig.ref('s')), isA<RemoteCoverFiles>());
        expect(rig.up.hits('/c.jpg'), 2);
      },
    );

    test('a body that is not an image never reaches the importer', () async {
      rig.start();
      rig.up.text('/c.jpg', '<html>login</html>');
      final r = await rig.fetch(rig.ref('s'));
      expect(retryOf(r), isNull);
      expect(rig.importer.calls, 0);
      expect(rig.onDisk(), isEmpty);
    });

    test('an image the importer refuses for good is remembered', () async {
      rig.start();
      rig.up.put('/c.jpg', jpegBytes());
      rig.importer.failure = const NativeFailure(
        kind: 'corrupt',
        transient: false,
      );
      expect(retryOf(await rig.fetch(rig.ref('s'))), isNull);
      expect(retryOf(await rig.fetch(rig.ref('s'))), isNull);
      expect(rig.importer.calls, 1);
      expect(rig.up.hits('/c.jpg'), 1);
      expect(rig.onDisk().values.expand((f) => f), isEmpty);
    });

    test(
      'a temporary importer failure is retried later and then works',
      () async {
        rig.start();
        rig.up.put('/c.jpg', jpegBytes());
        rig.importer.failure = const NativeFailure(kind: 'io', transient: true);
        final first = await rig.fetch(rig.ref('s'));
        expect(retryOf(first), rig.clock.now().add(minute));

        rig.importer.failure = null;
        rig.clock.advance(const Duration(seconds: 61));
        expect(await rig.fetch(rig.ref('s')), isA<RemoteCoverFiles>());
        expect(rig.importer.calls, 2);
      },
    );

    test(
      'an importer that throws (no native library) leaves no file',
      () async {
        rig.start();
        rig.up.put('/c.jpg', jpegBytes());
        rig.importer.throwsOnImport = true;
        final r = await rig.fetch(rig.ref('s'));
        expect(retryOf(r), isNotNull);
        expect(rig.onDisk().values.expand((f) => f), isEmpty);
      },
    );
  });

  group('disk', () {
    test(
      'while an import runs only a temp folder exists, never half a pair',
      () async {
        rig.start();
        rig.up.put('/c.jpg', jpegBytes());
        rig.importer.hold = Completer<void>();
        final load = rig.cache.load(rig.ref('s'));
        await until(() => rig.importer.calls == 1, what: 'the import to start');

        for (final names in rig.onDisk().values) {
          expect(names.where((n) => parseCoverFileName(n) != null), isEmpty);
        }
        expect(
          rig.onDisk().values.expand((n) => n).single,
          startsWith('.hilody-tmp-'),
        );

        rig.importer.hold!.complete();
        await load.result;
        final names = rig.onDisk().values.single;
        expect(names, hasLength(2));
        expect(names.every((n) => parseCoverFileName(n) != null), isTrue);
        load.release();
      },
    );

    test('a cover in use is not evicted, one that is released is', () async {
      rig.start(capBytes: 2500);
      for (final p in ['/a', '/b', '/c', '/d']) {
        rig.up.put(p, jpegBytes(500, p.length));
        rig.up.put('$p-x', jpegBytes(500, p.length + 7));
      }
      final inUse = rig.cache.load(rig.ref('a', path: '/a'));
      final held = files(await inUse.result);
      for (final p in ['/b', '/c', '/d']) {
        rig.clock.advance(const Duration(seconds: 1));
        await rig.fetch(rig.ref(p, path: p));
      }
      expect(File(held.fullPath).existsSync(), isTrue);
      expect(File(held.thumbPath).existsSync(), isTrue);
      expect(
        rig.onDisk().values.single.length,
        lessThan(8),
        reason: 'something else had to be evicted',
      );

      inUse.release();
      rig.clock.advance(const Duration(seconds: 1));
      await rig.fetch(rig.ref('e', path: '/d-x'));
      expect(File(held.fullPath).existsSync(), isFalse);
    });
  });

  test(
    'close cancels work, ends changes and turns later calls into no-ops',
    () async {
      rig.start();
      await holdRequest('/slow');
      final inFlight = rig.cache.load(rig.ref('s', path: '/slow'));
      await reached('/slow');

      await rig.cache.close();

      expect(await inFlight.result, isA<RemoteCoverNone>());
      await expectLater(rig.cache.changes, emitsDone);
      final late = rig.cache.load(rig.ref('t'));
      expect(await late.result, isA<RemoteCoverNone>());
      late.release();
      inFlight.release();
      inFlight.release();
      letGo('/slow');
      expect(await rig.up.settledSockets(), 0);
      expect(rig.onDisk(), isEmpty);
    },
  );

  group('review fixes', () {
    test(
      'an I/O failure of the importer is retried, not held against the image',
      () async {
        rig.start();
        rig.up.put('/c.jpg', jpegBytes());
        rig.importer.failure = const NativeFailure(
          kind: 'io',
          transient: false,
        );
        expect(
          retryOf(await rig.fetch(rig.ref('s'))),
          rig.clock.now().add(minute),
        );

        rig.importer.failure = null;
        rig.clock.advance(const Duration(seconds: 61));
        expect(await rig.fetch(rig.ref('s')), isA<RemoteCoverFiles>());
        expect(rig.importer.calls, 2);
      },
    );

    test('an importer verdict of unsupported stays for the run', () async {
      rig.start();
      rig.up.put('/c.jpg', jpegBytes());
      rig.importer.failure = const NativeFailure(
        kind: 'unsupported',
        transient: false,
      );
      expect(retryOf(await rig.fetch(rig.ref('s'))), isNull);
      await rig.fetch(rig.ref('s'));
      expect(rig.importer.calls, 1);
    });

    test('a released import keeps its slot until it ends', () async {
      rig.up.put('/a.jpg', jpegBytes(600, 1));
      rig.up.put('/b.jpg', jpegBytes(600, 2));
      final cache = rig.start(maxRunning: 1);
      final hold = rig.importer.hold = Completer<void>();
      final first = cache.load(rig.ref('a', path: '/a.jpg'));
      await until(() => rig.importer.calls == 1, what: 'the first import');
      first.release();
      final second = cache.load(rig.ref('b', path: '/b.jpg'));
      // reuse-ok: test-real-sleep: negative-wait: the second fetch must not start while the first import runs
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(rig.up.hits('/b.jpg'), 0);
      expect(rig.importer.calls, 1);
      hold.complete();
      expect(await second.result, isA<RemoteCoverFiles>());
      second.release();
    });

    test('an import that never ends is cut off and frees its slot', () async {
      rig.start(
        maxRunning: 1,
        importTimeout: const Duration(milliseconds: 100),
      );
      rig.up.put('/c.jpg', jpegBytes());
      rig.up.put('/d.jpg', jpegBytes(300, 4));
      rig.importer.hold = Completer<void>();
      final stuck = await rig.fetch(rig.ref('a'));
      expect(retryOf(stuck), isNotNull);

      rig.importer.hold = null;
      expect(
        await rig.fetch(rig.ref('b', path: '/d.jpg')),
        isA<RemoteCoverFiles>(),
      );
    });

    test(
      'an urgent load joining a waiting ordinary job moves it forward',
      () async {
        rig.start(maxRunning: 1);
        await holdRequest('/slow');
        for (final p in ['/y1', '/x', '/y2']) {
          rig.up.put(p, jpegBytes(300, p.length));
        }
        final running = rig.cache.load(rig.ref('a', path: '/slow'));
        await reached('/slow');
        final y1 = rig.cache.load(rig.ref('y1', path: '/y1'));
        final x = rig.cache.load(rig.ref('x', path: '/x'));
        final y2 = rig.cache.load(rig.ref('y2', path: '/y2'));
        await pumpEventQueue();
        final urgentX = rig.cache.load(rig.ref('x', path: '/x'), urgent: true);

        letGo('/slow');
        for (final l in [running, y1, x, y2, urgentX]) {
          await l.result;
        }
        final order = [
          for (final r in rig.up.requests)
            if (r.path != '/slow') r.path,
        ];
        expect(order, ['/x', '/y1', '/y2']);
      },
    );

    test(
      'a failure that lands after the plugin was removed is not remembered',
      () async {
        rig.start();
        rig.up.holds['/late'] = Completer<void>();
        final load = rig.cache.load(rig.ref('s', path: '/late'));
        await reached('/late');

        await rig.rows.transaction(() async {
          await rig.rows.remove(rig.installId);
          rig.row = await rig.installRow();
        });
        await load.result;
        letGo('/late');
        await rig.up.settledSockets();
        load.release();

        rig.up.put('/late', jpegBytes());
        expect(
          await rig.fetch(rig.ref('s', path: '/late')),
          isA<RemoteCoverFiles>(),
        );
      },
    );
  });
}

/// The key the scripted importer gives to [bytes] (it follows the bytes).
String _keyOfBytes(List<int> bytes) {
  var h = 7;
  for (final b in bytes) {
    h = (h * 31 + b) & 0xFFFFFFFF;
  }
  return 'ab/${h.toRadixString(16).padLeft(32, '0')}';
}
