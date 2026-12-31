import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:hilody/src/playback/data/stream_proxy/playthrough.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/data/stream_proxy/upstream_opener.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../stream_cache/store_harness.dart';
import 'support/cache_harness.dart';

const _limits = ProxyLimits(
  chunkBytes: 32 << 10,
  readBytes: 8 << 10,
  markerScan: 1024,
  maxTagBytes: 2048,
  reconnectDelay: Duration.zero,
  reconnectDelayCap: Duration.zero,
);

const _size = 200000;

/// What the earlier playback left stored.
const _stored = 100000;

/// The one request that checks what was left.
const _probe = '${_stored - (64 << 10)}-${_stored - 1}';

void main() {
  late Directory dir;
  late StreamStore store;
  late RangeServer server;
  late CacheHub hub;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('resumed');
    store = StreamStore(dir, freeSpace: (_) async => null);
    await store.ready;
  });
  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  void serve(Uint8List data) {
    server = RangeServer(data);
    hub = CacheHub(server, _limits);
    server.clock = hub.clock;
  }

  Playthrough playthrough({Future<bool> Function()? mayKeep}) =>
      cachePlaythrough(store, hub, mayKeep: mayKeep);

  /// An earlier playback stored the first [_stored] bytes.
  Future<StreamCopy> partial({String? etag}) async {
    serve(patternedMp3(_size));
    server.etag = etag;
    final p = playthrough();
    await openFrom(store, hub, p);
    await playBody(hub, p, 0, _stored - 1);
    p.end();
    await settleStore(store);
    server.asked.clear();
    final copy = store.lookup(songKey)!;
    expect(copy.ranges.ranges, [(0, _stored)]);
    return copy;
  }

  /// What the store holds of the whole song, or null.
  Future<List<int>?> stored() async {
    await settleStore(store);
    final copy = store.lookup(songKey);
    if (copy == null || !copy.ranges.covers(copy.info.total)) return null;
    return readAll(store, copy);
  }

  /// Plays the song again and expects the file upstream has now, from a new
  /// copy.
  Future<void> expectReplaced(StreamCopy old) async {
    final p = playthrough();
    await openFrom(store, hub, p);
    expect((await playBody(hub, p)).bytes, server.data);
    expect(old.dead, isTrue);
    expect(await stored(), server.data);
  }

  test('a partial copy is checked, then only the rest is asked', () async {
    final old = await partial();
    final p = playthrough();
    await openFrom(store, hub, p);
    expect(server.asked, [_probe]);
    expect((await playBody(hub, p)).bytes, server.data);
    for (final range in server.asked.skip(1)) {
      expect(int.parse(range.split('-').first), greaterThanOrEqualTo(_stored));
    }
    expect(await stored(), server.data);
    expect(old.dead, isFalse);
  });

  test('another file of the same size replaces the copy', () async {
    final old = await partial();
    server.data[_stored - 1] ^= 1;
    await expectReplaced(old);
  });

  test('a file of another size replaces the copy', () async {
    final old = await partial();
    // The same bytes, and more after them.
    serve(patternedMp3(_size + 1000));
    await expectReplaced(old);
  });

  test('a server that ignores the range replaces the copy', () async {
    final old = await partial();
    server.ranges = false;
    await expectReplaced(old);
  });

  for (final (name, fail, code)
      in <(String, void Function(RangeServer), String)>[
        ('cannot be reached', (s) => s.offlineFrom = 0, 'unreachable'),
        ('stops early', (s) => s.breakAfter = 100, 'stall'),
      ]) {
    test('a check that $name fails the open and keeps the copy', () async {
      final old = await partial();
      fail(server);
      final p = playthrough();
      final first = await firstChunk(hub, p);
      final error = (first as Err<ChunkResult, RemoteFailure?>).error;
      expect(error?.code, code);
      p.end();
      await store.settle();
      expect(store.lookup(songKey), same(old));
      expect(old.ranges.ranges, [(0, _stored)]);
    });
  }

  test('a stored start that fails the format check is dropped', () async {
    await partial();
    final name = (await files(dir)).firstWhere((f) => f.endsWith('.data'));
    final file = File('${dir.path}/$name');
    file.writeAsBytesSync(file.readAsBytesSync()..fillRange(0, 8192, 0));
    final p = playthrough();
    final first = await firstChunk(hub, p) as Ok<ChunkResult, RemoteFailure?>;
    final out = await sniffChunk(hub, p, first.value as ChunkOpen);
    expect(out, isA<OpenFailed>());
    await store.settle();
    expect(store.lookup(songKey), isNull);
  });

  group('the version the server names', () {
    // The bytes checked are the same: only the name tells the files apart.
    for (final (kind, before, after) in [
      ('strong', 'one', 'two'),
      ('weak', 'W/one', 'W/two'),
    ]) {
      test('another $kind one replaces a partial copy', () async {
        final old = await partial(etag: before);
        server.etag = after;
        await expectReplaced(old);
      });
    }

    test('the same one keeps it', () async {
      final old = await partial(etag: 'one');
      final p = playthrough();
      await openFrom(store, hub, p);
      expect((await playBody(hub, p)).bytes, server.data);
      expect(await stored(), server.data);
      expect(old.dead, isFalse);
    });

    for (final (after, kept) in [('two', false), ('W/two', true)]) {
      test('$after in the middle of a song keeps the copy: $kept', () async {
        final old = await partial(etag: 'one');
        final p = playthrough();
        await openFrom(store, hub, p);
        server.etag = after;
        // The song goes on either way.
        expect((await playBody(hub, p)).bytes, server.data);
        await settleStore(store);
        expect(old.dead, !kept);
        expect(await stored(), kept ? server.data : null);
      });
    }

    test('one that changes while the start is read stores nothing', () async {
      serve(patternedMp3(_size));
      server.etag = 'one';
      final p = playthrough();
      final first = await firstChunk(hub, p) as Ok<ChunkResult, RemoteFailure?>;
      server.etag = 'two';
      // As a second chunk of the format check would see it.
      await firstChunk(hub, p);
      await sniffChunk(hub, p, first.value as ChunkOpen);
      await settleStore(store);
      expect(store.lookup(songKey), isNull);
    });
  });

  group('a renewed link', () {
    /// A resumed playback that has read what was stored and nothing else.
    Future<(Playthrough, StreamCopy)> resumed() async {
      final old = await partial();
      final p = playthrough();
      await openFrom(store, hub, p);
      p.answerGen = 1;
      server.asked.clear();
      return (p, old);
    }

    /// The check before the first request of the renewed link.
    const check = _probe;

    test('to the same file is checked once and stored on', () async {
      final (p, old) = await resumed();
      p.answerGen = 2;
      expect((await playBody(hub, p)).bytes, server.data);
      expect(server.asked.first, check);
      expect(server.asked.where((r) => r == check), hasLength(1));
      expect(await stored(), server.data);
      expect(old.dead, isFalse);
    });

    test('to another file drops the copy and the song goes on', () async {
      final (p, old) = await resumed();
      p.answerGen = 2;
      server.data[_stored - 1] ^= 1;
      final got = await playBody(hub, p, _stored);
      expect(got.bytes, server.data.sublist(_stored));
      await settleStore(store);
      expect(old.dead, isTrue);
      expect(await files(dir), isEmpty);
    });

    test('that cannot be checked stores nothing more', () async {
      final (p, old) = await resumed();
      p.answerGen = 2;
      // Only the check ends early; the song's own requests do not.
      server.breakAfter = 100;
      expect((await playBody(hub, p)).bytes, server.data);
      p.end();
      await settleStore(store);
      expect(old.dead, isFalse);
      expect(store.lookup(songKey)!.ranges.ranges, [(0, _stored)]);
    });

    test('that was not renewed is not checked again', () async {
      final (p, _) = await resumed();
      expect((await playBody(hub, p)).bytes, server.data);
      expect(server.asked, isNot(contains(check)));
    });

    test('before enough stored bytes stores nothing more', () async {
      final (p, old) = await resumed();
      p.answerGen = 2;
      // A seek past what is stored: nothing right before it to compare.
      final got = await playBody(hub, p, _stored + 50000);
      expect(got.bytes, server.data.sublist(_stored + 50000));
      await settleStore(store);
      expect(store.lookup(songKey)!.ranges.ranges, [(0, _stored)]);
      expect(old.dead, isFalse);
    });
  });

  group('the source of a resumed copy', () {
    test('that allows it gets the rest stored', () async {
      await partial();
      final answer = Completer<bool>();
      final p = playthrough(mayKeep: () => answer.future);
      await openFrom(store, hub, p);
      await playBody(hub, p);
      await store.settle();
      expect(store.lookup(songKey)!.ranges.ranges, [(0, _stored)]);
      answer.complete(true);
      expect(await stored(), server.data);
    });

    test('that cannot answer keeps the copy as it was', () async {
      await partial();
      final p = playthrough(mayKeep: () async => throw StateError('gone'));
      await openFrom(store, hub, p);
      expect((await playBody(hub, p)).bytes, server.data);
      p.end();
      await settleStore(store);
      expect(store.lookup(songKey)!.ranges.ranges, [(0, _stored)]);
    });
  });
}
