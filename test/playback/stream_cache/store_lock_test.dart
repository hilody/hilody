import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store_lock.dart';

import 'other_process.dart';
import 'store_harness.dart';

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('lock'));
  tearDown(() => dir.delete(recursive: true));

  /// Another process takes the folder over, as it would after a recreation.
  Future<OtherProcess> takeOver() async {
    await File('${dir.path}/.lock').delete();
    final other = await OtherProcess.tryLock(dir);
    expect(other.gotLock, isTrue);
    await File('${dir.path}/.owner').writeAsString('other');
    return other;
  }

  test(
    'a second lock in this process is refused and keeps the first',
    () async {
      final first = await StreamStoreLock.acquire(dir, 'one');
      expect(first, isNotNull);
      expect(await StreamStoreLock.acquire(dir, 'two'), isNull);

      final other = await OtherProcess.tryLock(dir);
      expect(other.gotLock, isFalse);
      await other.stop();
      expect(await first!.stillMine(), isTrue);
      await first.release();
    },
  );

  test('a folder locked by another process is not taken', () async {
    final other = await OtherProcess.tryLock(dir);
    expect(other.gotLock, isTrue);
    expect(await StreamStoreLock.acquire(dir, 'one'), isNull);
    await other.stop();

    final lock = await StreamStoreLock.acquire(dir, 'one');
    expect(lock, isNotNull);
    await lock!.release();
  });

  test('a deleted or rewritten owner file is no longer mine', () async {
    final lock = (await StreamStoreLock.acquire(dir, 'one'))!;
    await File('${dir.path}/.owner').writeAsString('two');
    expect(await lock.stillMine(), isFalse);
    await File('${dir.path}/.owner').delete();
    expect(await lock.stillMine(), isFalse);
    await lock.release();
  });

  test('a second store is off and leaves the first one locked', () async {
    final first = await openStore(dir);
    final second = await openStore(dir);
    expect(second.enabled, isFalse);
    expect(await second.create(song, info()), isNull);
    await second.close();

    final other = await OtherProcess.tryLock(dir);
    expect(other.gotLock, isFalse);
    await other.stop();
    expect(await first.create(song, info()), isNotNull);
  });

  test('nothing is written while another process holds the folder', () async {
    final other = await OtherProcess.tryLock(dir);
    final store = await openStore(dir);
    expect(store.enabled, isFalse);
    expect(await store.create(song, info()), isNull);
    expect(await files(dir), isEmpty);
    await other.stop();
  });

  test('a deleted folder is taken again and used', () async {
    final store = await openStore(dir);
    final old = (await store.create(song, info()))!;
    await dir.delete(recursive: true);

    // This call finds the folder gone and takes it again.
    expect(await store.create(song, info()), isNull);
    expect(old.dead, isTrue);
    final copy = (await store.create(song, info()))!;
    store.write(copy, 0, bytes(100));
    await store.commit(copy);
    expect(await files(dir), hasLength(2));
  });

  test('a commit that finds the folder gone takes it again', () async {
    final store = await openStore(dir);
    final old = (await store.create(song, info()))!;
    store.write(old, 0, bytes(100));
    await store.settle();
    await dir.delete(recursive: true);

    await store.commit(old);
    expect(old.dead, isTrue);
    expect(await store.create(song, info()), isNotNull);
  });

  test('nothing is written into a folder taken over', () async {
    final pauses = Pauses();
    final store = await openStore(dir, pauses: pauses);
    final copy = (await store.create(song, info()))!;
    store.write(copy, 0, bytes(100));
    await store.settle();
    await File('${dir.path}/.owner').writeAsString('other');

    pauses.hits.clear();
    await store.commit(copy);
    expect(pauses.hits, isNot(contains('commit.rename')));
  });

  test('a folder lost just before the rename gets no entry file', () async {
    final pauses = Pauses();
    final store = await openStore(dir, pauses: pauses);
    final copy = (await store.create(song, info()))!;
    store.write(copy, 0, bytes(100));
    final gate = pauses.hold('commit.rename');
    final commit = store.commit(copy);
    await gate.reached;
    final other = await takeOver();
    gate.release();
    await commit;

    expect((await files(dir)).where((f) => f.endsWith('.json')), isEmpty);
    await other.stop();
  });

  test('an entry file in a folder taken over is not deleted', () async {
    final pauses = Pauses();
    final store = await openStore(dir, pauses: pauses);
    final copy = (await store.create(song, info()))!;
    store.write(copy, 0, bytes(100));
    await store.commit(copy);
    final gate = pauses.hold('drop.json');
    final dropped = store.drop(song);
    await gate.reached;
    final other = await takeOver();
    gate.release();

    expect(await dropped, isFalse);
    expect((await files(dir)).where((f) => f.endsWith('.json')), hasLength(1));
    await other.stop();
  });

  test('no data file is made in a folder taken over', () async {
    final pauses = Pauses();
    final store = await openStore(dir, pauses: pauses);
    final gate = pauses.hold('create');
    final created = store.create(song, info());
    await gate.reached;
    final other = await takeOver();
    gate.release();

    expect(await created, isNull);
    expect(await files(dir), isEmpty);
    await other.stop();
  });

  test('a group folder taken over mid deletion stays', () async {
    final pauses = Pauses();
    final store = await openStore(dir, pauses: pauses);
    await store.create(song, info());
    final gate = pauses.hold('drop.data');
    final deleted = store.deleteGroup(StreamRoute.cloud, 'source');
    await gate.reached;
    final other = await takeOver();
    gate.release();

    expect(await deleted, isFalse);
    expect(await Directory('${dir.path}/${song.group}').exists(), isTrue);
    await other.stop();
  });

  test('a deleted folder someone else now holds is left alone', () async {
    final store = await openStore(dir);
    final old = (await store.create(song, info()))!;
    store.write(old, 0, bytes(50));
    await store.settle();
    await dir.delete(recursive: true);
    await dir.create();
    final other = await OtherProcess.tryLock(dir);
    expect(other.gotLock, isTrue);

    expect(await store.create(song, info()), isNull);
    expect(store.enabled, isFalse);
    expect(store.write(old, 50, bytes(10, 50)), isFalse);
    await store.commit(old);
    expect(await files(dir), isEmpty);
    await other.stop();
  });
}
