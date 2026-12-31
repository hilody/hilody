import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';

import 'store_harness.dart';

void main() {
  late Directory dir;
  late Pauses pauses;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('store');
    pauses = Pauses();
  });
  tearDown(() => dir.delete(recursive: true));

  Future<List<String>> jsons() async => [
    for (final name in await files(dir))
      if (name.endsWith('.json')) name,
  ];

  Future<StreamCopy> stored(StreamStore store, [int salt = 0]) async {
    final copy = (await store.create(song, info()))!;
    expect(store.write(copy, 0, bytes(100, 0, salt)), isTrue);
    await store.commit(copy);
    return copy;
  }

  test('writes in any order read back, also in a later run', () async {
    var store = StreamStore(dir);
    await store.ready;
    var copy = (await store.create(song, info()))!;
    store
      ..write(copy, 60, bytes(20, 60))
      ..write(copy, 0, bytes(30));
    await store.closeCopy(copy);
    await store.close();

    store = await openStore(dir);
    copy = store.lookup(song)!;
    expect(copy.ranges.ranges, [(0, 30), (60, 80)]);
    expect(await readAll(store, copy), bytes(30));
    final reader = (await store.openReader(copy))!;
    expect(await reader.read(65, 5), bytes(5, 65));
    expect(await reader.read(30, 5), isNull);
    // Overlapping writes fill only the gaps.
    store
      ..write(copy, 20, bytes(50, 20))
      ..write(copy, 75, bytes(25, 75));
    await store.settle();
    expect(copy.ranges.covers(100), isTrue);
    expect(await reader.read(0, 1000), bytes(100));
    await reader.close();
    expect(await reader.read(0, 10), isNull);
  });

  test('a write outside the file is refused', () async {
    final store = await openStore(dir);
    final copy = (await store.create(song, info()))!;
    expect(store.write(copy, 90, bytes(11)), isFalse);
    expect(store.write(copy, -1, bytes(5)), isFalse);
    expect(await store.create(song, info(0)), isNull);
  });

  test('a dropped copy takes no more bytes, held or late', () async {
    final store = await openStore(dir, pauses: pauses);
    final old = (await store.create(song, info()))!;
    final gate = pauses.hold('write');
    expect(store.write(old, 0, bytes(100, 0, 1)), isTrue);
    await gate.reached;
    final next = store.create(song, info());
    gate.release();
    final copy = (await next)!;
    expect(old.dead, isTrue);
    expect(old.ranges.length, 0);
    expect(store.write(old, 0, bytes(100, 0, 1)), isFalse);
    await store.settle();
    expect(copy.ranges.length, 0);
    expect(await files(dir), [endsWith('.${copy.code}.data')]);
  });

  test('a commit held across a drop publishes nothing', () async {
    final store = await openStore(dir, pauses: pauses);
    final old = (await store.create(song, info()))!;
    store.write(old, 0, bytes(100));
    final rename = pauses.hold('commit.rename');
    final commit = store.commit(old);
    await rename.reached;

    pauses.hits.clear();
    final unlink = pauses.hold('drop.json');
    final next = store.create(song, info());
    await pumpEventQueue();
    expect(pauses.hits, isEmpty, reason: 'the drop waits for the commit');
    rename.release();
    await unlink.reached;
    expect(await jsons(), isEmpty);
    unlink.release();
    await commit;
    final copy = (await next)!;
    await store.commit(copy);
    expect(await jsons(), isEmpty);
    expect(await files(dir), hasLength(1));
  });

  group('a crash', () {
    // What a new store finds on the disk as it was at one point.
    Future<(StreamStore, List<int>?)> reopen(Directory crashed) async {
      final store = await openStore(crashed);
      final copy = store.lookup(song);
      return (store, copy == null ? null : await readAll(store, copy));
    }

    test('between the steps of a drop and recreate', () async {
      final store = await openStore(dir, pauses: pauses);
      await stored(store, 1);
      final step2 = pauses.hold('drop.json');
      final step3 = pauses.hold('drop.data');
      final step4 = pauses.hold('create');
      final next = store.create(song, info());

      await step2.reached;
      final after1 = await snapshot(dir);
      step2.release();
      await step3.reached;
      final after2 = await snapshot(dir);
      step3.release();
      await step4.reached;
      final after3 = await snapshot(dir);
      step4.release();
      await next;
      final after4 = await snapshot(dir);

      expect((await reopen(after1)).$2, bytes(100, 0, 1));
      for (final crashed in [after2, after3, after4]) {
        expect((await reopen(crashed)).$2, isNull);
        expect(await files(crashed), isEmpty);
      }
    });

    test('during a commit keeps the previous entry file', () async {
      final store = await openStore(dir, pauses: pauses);
      final copy = (await store.create(song, info()))!;
      store.write(copy, 0, bytes(40));

      var gate = pauses.hold('commit.rename');
      var commit = store.commit(copy);
      await gate.reached;
      final first = await snapshot(dir);
      gate.release();
      await commit;

      store.write(copy, 40, bytes(60, 40));
      gate = pauses.hold('commit.rename');
      commit = store.commit(copy);
      await gate.reached;
      final second = await snapshot(dir);
      gate.release();
      await commit;

      expect((await files(first)).any((f) => f.endsWith('.tmp')), isTrue);
      expect((await reopen(first)).$2, isNull);
      expect(await files(first), isEmpty);
      expect((await reopen(second)).$2, bytes(40));
      expect(await files(second), hasLength(2));
    });
  });

  test('an old entry file never describes a newer data file', () async {
    final store = await openStore(dir);
    await stored(store, 1);
    final json = File('${dir.path}/${(await jsons()).single}');
    final old = await json.readAsBytes();
    final copy = (await store.create(song, info()))!;
    store.write(copy, 90, bytes(10, 90));
    await store.settle();
    await json.writeAsBytes(old);

    final crashed = await openStore(await snapshot(dir));
    expect(crashed.lookup(song), isNull);
  });

  test('a short or missing data file drops the copy', () async {
    var store = StreamStore(dir);
    await store.ready;
    await stored(store);
    await store.close();
    final data = File(
      '${dir.path}/${(await files(dir)).firstWhere((f) => f.endsWith('.data'))}',
    );
    await data.writeAsBytes(bytes(99));
    store = await openStore(dir);
    expect(store.lookup(song), isNull);
    expect(await files(dir), isEmpty);

    // Cleared while running: neither read nor recreated with holes.
    final copy = await stored(store);
    await store.closeCopy(copy);
    for (final name in await files(dir)) {
      if (name.endsWith('.data')) await File('${dir.path}/$name').delete();
    }
    expect(store.write(copy, 0, bytes(10)), isFalse, reason: 'all stored');
    expect(await store.openReader(copy), isNull);
    await store.settle();
    expect(store.lookup(song), isNull);
    expect(await files(dir), isEmpty);
  });

  test('no new copy when the old entry file cannot be deleted', () async {
    final store = await openStore(dir);
    await stored(store);
    final path = '${dir.path}/${(await jsons()).single}';
    await File(path).delete();
    await File('$path/x').create(recursive: true);

    expect(await store.create(song, info()), isNull);
    await Directory(path).delete(recursive: true);
    expect(await store.create(song, info()), isNull);
    expect(store.lookup(song), isNull);
  });

  test('a failed write leaves a partial copy and throws nothing', () async {
    var full = false;
    final store = StreamStore(
      dir,
      pause: (step) async {
        if (full && step == 'write') {
          throw const FileSystemException('No space left on device');
        }
      },
    );
    addTearDown(store.close);
    await store.ready;
    final copy = (await store.create(song, info()))!;
    store.write(copy, 0, bytes(30));
    await store.settle();
    full = true;
    store.write(copy, 30, bytes(30, 30));
    await store.settle();
    full = false;
    expect(store.write(copy, 60, bytes(10, 60)), isFalse);
    await store.closeCopy(copy);
    expect(store.lookup(song)!.ranges.ranges, [(0, 30)]);
    expect(await jsons(), hasLength(1));
  });

  Future<StreamStore> failingOnce(String step) async {
    var failed = false;
    final store = StreamStore(
      dir,
      pause: (at) async {
        if (at == step && !failed) {
          failed = true;
          throw const FileSystemException('I/O error');
        }
      },
    );
    addTearDown(store.close);
    await store.ready;
    return store;
  }

  test('a copy whose data could not be flushed is never published', () async {
    final store = await failingOnce('commit.flush');
    final copy = (await store.create(song, info()))!;
    store.write(copy, 0, bytes(100));
    await store.commit(copy);
    await store.closeCopy(copy);
    await store.settle();
    expect(copy.dead, isTrue);
    expect(store.lookup(song), isNull);
    expect(await files(dir), isEmpty);
  });

  test('a whole song is published while it is still open', () async {
    final store = await openStore(dir);
    final copy = (await store.create(song, info()))!;
    store.write(copy, 0, bytes(99));
    await store.settle();
    expect(await jsons(), isEmpty);
    store.write(copy, 99, bytes(1, 99));
    await store.settle();
    expect(await jsons(), hasLength(1));
  });

  test('a failed entry write is tried again at the next commit', () async {
    final store = await failingOnce('commit.rename');
    final copy = (await store.create(song, info()))!;
    store.write(copy, 0, bytes(60));
    await store.commit(copy);
    expect(await jsons(), isEmpty);
    await store.commit(copy);
    expect(await jsons(), hasLength(1));
  });

  test('the queue is bounded; the head is taken once outside it', () async {
    const mib = 1 << 20;
    final store = await openStore(dir, pauses: pauses);
    final copy = (await store.create(song, info(20 * mib)))!;
    final gate = pauses.hold('write');
    expect(store.write(copy, 10 * mib, Uint8List(3 * mib)), isTrue);
    expect(store.write(copy, 13 * mib, Uint8List(2 * mib)), isFalse);
    expect(store.writeHead(copy, Uint8List(16 * mib + 1)), isFalse);
    expect(store.writeHead(copy, Uint8List(8 * mib)), isTrue);
    expect(store.writeHead(copy, Uint8List(10)), isFalse);
    gate.release();
    await store.settle();
    expect(copy.ranges.ranges, [(0, 8 * mib), (10 * mib, 13 * mib)]);
    // 8 MiB of new bytes commit by themselves.
    expect(await jsons(), hasLength(1));
    expect(store.write(copy, 13 * mib, Uint8List(2 * mib)), isTrue);
  });

  test('a full queue takes nothing until it is half empty', () async {
    const mib = 1 << 20;
    final store = await openStore(dir, pauses: pauses);
    final copy = (await store.create(song, info(20 * mib)))!;
    bool add(int at) => store.write(copy, at * mib, Uint8List(mib));
    var gate = pauses.hold('write');
    for (var at = 0; at < 4; at++) {
      expect(add(at), isTrue);
    }
    expect(add(4), isFalse);
    await gate.reached;
    // Lets exactly one queued write finish.
    Future<void> drainOne() async {
      final next = pauses.hold('write');
      gate.release();
      gate = next;
      await next.reached;
    }

    await drainOne();
    expect(add(5), isFalse);
    await drainOne();
    expect(add(6), isTrue);
    gate.release();
    await store.settle();
    expect(copy.ranges.ranges, [(0, 4 * mib), (6 * mib, 7 * mib)]);
  });

  test('a cap of zero writes nothing to disk', () async {
    final store = await openStore(dir, pauses: pauses);
    store.hold(song);
    final copy = (await store.create(song, info()))!;
    final gate = pauses.hold('write');
    expect(store.write(copy, 0, bytes(50)), isTrue);
    await gate.reached;
    await store.setCap(0);
    expect(store.capBytes, 0);
    gate.release();
    await store.settle();
    expect(copy.ranges.length, 0);
    expect(store.write(copy, 50, bytes(50, 50)), isFalse);
    expect(store.writeHead(copy, bytes(10)), isFalse);

    final other = StreamKey(StreamRoute.cloud, 'source', 'other.mp3');
    expect(await store.create(other, info()), isNull);
    expect(await files(dir), hasLength(1));
  });

  test('an open reader outlives the drop', () async {
    final store = await openStore(dir);
    final copy = await stored(store);
    final reader = (await store.openReader(copy))!;
    await store.drop(song);
    expect(await files(dir), isEmpty);
    expect(await reader.read(0, 100), bytes(100));
    await reader.close();
  });

  test('a closing store takes no more work', () async {
    final store = await openStore(dir, pauses: pauses);
    final copy = (await store.create(song, info()))!;
    store.write(copy, 0, bytes(50));
    await store.settle();
    final gate = pauses.hold('commit.rename');
    final closing = store.close();
    await gate.reached;
    expect(store.write(copy, 50, bytes(50, 50)), isFalse);
    final opened = store.openReader(copy);
    final created = store.create(song, info());
    gate.release();
    expect(await opened, isNull);
    expect(await created, isNull);
    await closing;
    expect(await jsons(), hasLength(1));
  });

  test('nothing is read or written before the scan ends', () async {
    final scan = pauses.hold('scan');
    final store = StreamStore(dir, pause: pauses.call);
    addTearDown(store.close);
    await scan.reached;
    expect(await store.create(song, info()), isNull);
    expect(await files(dir), isEmpty);
    scan.release();
    await store.ready;
    expect(await store.create(song, info()), isNotNull);
  });
}
