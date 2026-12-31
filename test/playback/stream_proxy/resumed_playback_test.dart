import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:hilody/src/playback/data/stream_proxy/playthrough.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/data/stream_proxy/upstream_opener.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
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

/// The data files under [dir] this process holds open for writing (Linux).
List<String> openForWriting(Directory dir) {
  final root = dir.resolveSymbolicLinksSync();
  final out = <String>[];
  for (final fd in Directory('/proc/self/fd').listSync(followLinks: false)) {
    final String path, info;
    try {
      path = Link(fd.path).targetSync();
      info = File('/proc/self/fdinfo/${fd.uri.pathSegments.last}')
          .readAsStringSync();
    } on FileSystemException {
      continue; // Closed meanwhile.
    }
    final flags = RegExp(r'flags:\s*([0-7]+)').firstMatch(info)![1]!;
    final writable = int.parse(flags, radix: 8) & 3 != 0;
    if (writable && path.startsWith(root) && path.endsWith('.data')) {
      out.add(path);
    }
  }
  return out;
}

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

  test('a file now shorter than what was stored replaces the copy', () async {
    final old = await partial();
    serve(patternedMp3(30000));
    await expectReplaced(old);
  });

  test(
    'a refused song fails the open and is resumed once it answers',
    () async {
      final old = await partial();
      server.failure = unreadable;
      final refused = playthrough();
      final first = await firstChunk(hub, refused);
      expect((first as Err<ChunkResult, RemoteFailure?>).error, unreadable);
      refused.end();
      await store.settle();
      expect(store.lookup(songKey), same(old));

      server
        ..failure = null
        ..asked.clear();
      final p = playthrough();
      await openFrom(store, hub, p);
      expect(server.asked, [_probe]);
      expect((await playBody(hub, p)).bytes, server.data);
      expect(await stored(), server.data);
      expect(old.dead, isFalse);
    },
  );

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

  group('the end of a file nearly stored', () {
    const short = _size - 3000;
    const fill = '${short - (64 << 10)}-${_size - 1}';

    /// A playback that stored all but the last bytes, then ends.
    Future<RangeServer> endShort({
      void Function(RangeServer)? arrange,
      String? etag,
    }) async {
      serve(patternedMp3(_size));
      server.etag = etag;
      final background = RangeServer(Uint8List.fromList(server.data))
        ..etag = etag;
      final p = cachePlaythrough(store, hub, background: background);
      await openFrom(store, hub, p);
      await playBody(hub, p, 0, short - 1);
      await settleStore(store);
      arrange?.call(background);
      server.asked.clear();
      p.end();
      await p.cacheSession!.filled;
      await store.settle();
      // Never through the playback's own opener, and no state of it moves.
      expect(server.asked, isEmpty);
      expect(p.dead, isNull);
      expect(hub.memory.of(p.url), isNull);
      return background;
    }

    test('is fetched once, in the background', () async {
      final background = await endShort();
      expect(background.asked, [fill]);
      expect(await stored(), server.data);
    });

    /// A playback that skipped two short stretches, 20000 bytes apart.
    Future<Playthrough> twoHoles(RangeServer background) async {
      final p = cachePlaythrough(store, hub, background: background);
      await openFrom(store, hub, p);
      await playBody(hub, p, 0, 99999);
      await playBody(hub, p, 110000, 129999);
      await playBody(hub, p, 140000);
      await settleStore(store);
      expect(store.lookup(songKey)!.ranges.ranges, [
        (0, 100000),
        (110000, 130000),
        (140000, _size),
      ]);
      // The playback's own handle, so the look for it below means something.
      expect(openForWriting(dir), isNotEmpty);
      return p;
    }

    const holes = ['34464-109999', '64464-139999'];

    test('with two holes close together is fetched whole', () async {
      serve(patternedMp3(_size));
      final background = RangeServer(server.data);
      final p = await twoHoles(background);
      p.end();
      await p.cacheSession!.filled;
      await store.settle();
      expect(background.asked, holes);
      expect(await stored(), server.data);
      expect(openForWriting(dir), isEmpty);
    });

    test('that stops midway leaves no file open for writing', () async {
      serve(patternedMp3(_size));
      // The first hole is fetched; the second finds the network gone.
      final background = RangeServer(server.data)..offlineFrom = 60000;
      final p = await twoHoles(background);
      p.end();
      await p.cacheSession!.filled;
      await store.settle();
      expect(openForWriting(dir), isEmpty);
      expect(background.asked, holes);
      expect(store.lookup(songKey)!.ranges.ranges, [
        (0, 130000),
        (140000, _size),
      ]);
    });

    test('is left when more than a megabyte is missing', () async {
      serve(patternedMp3(2 << 20));
      final background = RangeServer(server.data);
      final p = cachePlaythrough(store, hub, background: background);
      await openFrom(store, hub, p);
      p.end();
      await p.cacheSession!.filled;
      expect(background.asked, isEmpty);
    });

    for (final status in [401, 403, 404, 429]) {
      test('is given up on a $status', () async {
        final background = await endShort(
          arrange: (s) => s.failure = RemoteFailure(
            RemoteFailureKind.track,
            origin: const CloudOrigin('uid'),
            sourceName: 'Cloud',
            code: 'http-$status',
          ),
        );
        expect(background.asked, [fill]);
        expect(store.lookup(songKey)!.ranges.ranges, [(0, short)]);
      });
    }

    test('of another file is not spliced on', () async {
      await endShort(arrange: (s) => s.data[short - 1] ^= 1);
      expect(await files(dir), isEmpty);
    });

    test('under another version is not spliced on', () async {
      await endShort(etag: 'one', arrange: (s) => s.etag = 'two');
      expect(await files(dir), isEmpty);
    });

    test('is not fetched by two playbacks at once', () async {
      serve(patternedMp3(_size));
      final background = RangeServer(server.data);
      final gate = Completer<void>();
      background.hold = gate.future;
      final both = [
        for (var i = 0; i < 2; i++)
          cachePlaythrough(store, hub, background: background),
      ];
      await openFrom(store, hub, both.first);
      await playBody(hub, both.first, 0, short - 1);
      await settleStore(store);
      // The second takes the same copy.
      await openFrom(store, hub, both.last);
      for (final p in both) {
        p.end();
      }
      while (background.asked.isEmpty) {
        await pumpEventQueue();
      }
      gate.complete();
      for (final p in both) {
        await p.cacheSession!.filled;
      }
      expect(background.asked, [fill]);
    });

    test('stops when the store closes', () async {
      serve(patternedMp3(_size));
      final background = RangeServer(server.data);
      final gate = Completer<void>();
      background.hold = gate.future;
      final p = cachePlaythrough(store, hub, background: background);
      await openFrom(store, hub, p);
      await playBody(hub, p, 0, short - 1);
      await settleStore(store);
      p.end();
      while (background.asked.isEmpty) {
        await pumpEventQueue();
      }
      await store.close();
      gate.complete();
      await p.cacheSession!.filled;
      expect(background.cancelled, isTrue);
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
