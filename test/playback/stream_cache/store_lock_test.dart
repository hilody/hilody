import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store_lock.dart';

import 'other_process.dart';

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('lock'));
  tearDown(() => dir.delete(recursive: true));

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
}
