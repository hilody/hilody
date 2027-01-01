import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:path/path.dart' as p;

import 'store_harness.dart';

/// A head of 10 bytes, then two slots of 100.
const _total = 210;
final _free = Uint8List.fromList([0, 0, 0, 60, 102, 114, 101, 101]);

void main() {
  late Directory dir;
  late StreamStore store;

  StreamStore open({int capBytes = 1 << 30}) =>
      StreamStore(dir, capBytes: capBytes, freeSpace: (_) async => null);

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('hilody-slots-');
    store = open();
    await store.ready;
  });

  tearDown(() async {
    await store.close();
    dir.deleteSync(recursive: true);
  });

  Future<StreamCopy> start() async {
    final copy = (await store.create(song, info(_total)))!;
    store.writeHead(copy, bytes(10));
    return copy;
  }

  Future<void> slot(
    StreamCopy copy,
    int k, {
    int length = 40,
    int salt = 0,
    int limit = 1 << 20,
  }) async {
    final at = 10 + 100 * k;
    store.writeSlot(
      copy,
      at,
      bytes(length, at, salt),
      _free,
      at + 100,
      limit: limit,
    );
    await store.settle();
  }

  File data() => dir
      .listSync(recursive: true)
      .whereType<File>()
      .singleWhere((f) => p.extension(f.path) == '.data');

  Uint8List expected() => Uint8List(_total)
    ..setAll(0, bytes(10))
    ..setAll(10, bytes(40, 10))
    ..setAll(50, _free)
    ..setAll(110, bytes(40, 110))
    ..setAll(150, _free);

  test('a slot is present whole, its padding a hole that counts nothing and '
      'reads as zeros', () async {
    final copy = await start();

    await slot(copy, 1);
    expect(data().lengthSync(), _total);
    expect(copy.complete, isFalse);
    await slot(copy, 0);

    expect(copy.complete, isTrue);
    expect(copy.bytes, 10 + 2 * 48);
    expect(store.totalBytes, 10 + 2 * 48);
    final reader = (await store.openReader(copy))!;
    expect(await reader.read(0, _total), expected());
    await reader.close();
  });

  test('the padding is still not counted after a restart', () async {
    final copy = await start();
    await slot(copy, 0);
    await slot(copy, 1);
    await store.close();

    store = open();
    await store.ready;

    expect(store.whole(song)!.bytes, 10 + 2 * 48);
    expect(await store.measure(), 10 + 2 * 48);
    expect(await store.wouldDrop(10 + 2 * 48), 0);
    expect(await store.wouldDrop(10), 10 + 2 * 48);
  });

  test('a slot that was not written whole is not marked', () async {
    await store.close();
    final pauses = Pauses();
    store = StreamStore(dir, freeSpace: (_) async => null, pause: pauses.call);
    addTearDown(pauses.releaseAll);
    await store.ready;
    final copy = await start();
    await store.settle();
    final gate = pauses.hold('write');
    store.writeSlot(copy, 10, bytes(40, 10), _free, 110, limit: 1 << 20);
    await gate.reached;
    expect(copy.ranges.availableEnd(10), isNull);
    gate.release();
    await store.settle();
    expect(copy.ranges.availableEnd(10), 110);
  });

  test('the same slot again keeps the copy; other bytes drop it', () async {
    final copy = await start();
    await slot(copy, 0);
    await slot(copy, 0);
    expect(copy.dead, isFalse);
    expect(copy.bytes, 10 + 48);

    await slot(copy, 0, salt: 1);

    expect(copy.dead, isTrue);
    expect(store.lookup(song), isNull);
  });

  test('a copy whose bytes on disk pass the limit is dropped', () async {
    final copy = await start();
    await slot(copy, 0, limit: 10 + 48);
    expect(copy.dead, isFalse);

    await slot(copy, 1, limit: 10 + 48);

    expect(store.lookup(song), isNull);
  });
}
