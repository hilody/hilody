import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/data/stream_cache/cache_session.dart';
import 'package:hilody/src/playback/data/stream_cache/next_filler.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:hilody/src/playback/data/stream_proxy/body_pump.dart';
import 'package:hilody/src/playback/data/stream_proxy/playthrough.dart';
import 'package:hilody/src/playback/data/stream_proxy/upstream_opener.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../stream_proxy/support/cache_harness.dart';
import '../support/manual_open_clock.dart';
import 'store_harness.dart';

/// Too much to be completed by the playback itself when it closes.
const _size = 2 << 20;

/// Where [_Stalling] stops answering.
const _stall = 100000;

/// A server whose body hangs from [_stall] on until it is closed.
class _Stalling extends RangeServer {
  _Stalling(super.data);

  final closed = Completer<void>();
  var stalled = false;

  @override
  Future<BodyResult<ChunkResult>> open(
    UpstreamTarget target,
    int start,
    int? end, {
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  }) async {
    final result = await super.open(
      target,
      start,
      end,
      cancel: cancel,
      deadline: deadline,
      takeRequest: takeRequest,
    );
    if (result case Ok(value: final ChunkOpen o)) {
      return Ok(
        ChunkOpen(
          _StallingBody(o.handle as RangeBody, this),
          o.start,
          o.end,
          o.total,
          o.target,
          etag: o.etag,
        ),
      );
    }
    return result;
  }
}

class _StallingBody implements UpstreamBody {
  _StallingBody(this.inner, this.server);

  final RangeBody inner;
  final _Stalling server;

  @override
  int get status => inner.status;
  @override
  int get totalLength => inner.totalLength;
  @override
  bool get rangeHonoured => inner.rangeHonoured;

  @override
  Future<BodyResult<UpstreamRead>> read({
    required int maxBytes,
    required Duration wait,
  }) async {
    if (inner.at >= _stall) {
      server.stalled = true;
      await server.closed.future;
      return const Err(null);
    }
    return inner.read(maxBytes: maxBytes, wait: wait);
  }

  @override
  Future<void> close() async {
    if (!server.closed.isCompleted) server.closed.complete();
  }
}

void main() {
  late Directory dir;
  late StreamStore store;
  late ManualOpenClock clock;
  late StreamController<void> changes;
  late NextFiller filler;
  late RangeServer server;
  late CacheHub hub;
  var allowed = true;

  final data = patternedMp3(_size);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('filler');
    store = StreamStore(dir, freeSpace: (_) async => null);
    await store.ready;
    clock = ManualOpenClock();
    changes = StreamController<void>.broadcast();
    allowed = true;
    filler = NextFiller(
      allowed: () => allowed,
      changes: [changes.stream],
      clock: clock,
    );
    server = RangeServer(data);
    hub = CacheHub(server, cacheLimits);
  });
  tearDown(() async {
    filler.close();
    await changes.close();
    await store.close();
    await dir.delete(recursive: true);
  });

  /// The song being played: a stream without anything to store.
  Playthrough current({bool opened = true}) {
    final p = Playthrough(
      url: 'current',
      origin: const CloudOrigin('uid'),
      gen: 1,
      itemId: 'current',
      limits: cacheLimits,
      clock: hub.clock,
      onCut: (_, _, _) {},
      onEnded: (_) {},
    );
    addTearDown(p.end);
    filler.watch(p);
    if (opened) {
      p.opened.complete(const OpenDone());
      p.refs = 1;
      filler.update();
    }
    return p;
  }

  /// The stream the engine opened for the next song and has not read.
  Future<Playthrough> next(
    RangeServer background, {
    Future<bool> Function()? mayKeep,
  }) async {
    final p = cachePlaythrough(
      store,
      hub,
      mayKeep: mayKeep,
      background: background,
    );
    filler.watch(p);
    await openFrom(store, hub, p);
    p.opened.complete(const OpenDone());
    p.refs = 1;
    server.asked.clear();
    filler.update();
    return p;
  }

  /// Lets the wait before a download pass, and what it started get going.
  Future<void> idle() async {
    clock.advance(filler.settle);
    await settleStore(store);
  }

  Future<void> finished(Playthrough p) async {
    while (!p.cacheSession!.fillTried) {
      await pumpEventQueue();
    }
    await store.settle();
  }

  Future<List<int>?> stored() async {
    await settleStore(store);
    final copy = store.lookup(songKey);
    if (copy == null || !copy.ranges.covers(copy.info.total)) return null;
    return readAll(store, copy);
  }

  test('waits until the song played has sent its last byte', () async {
    final playing = current();
    final first = playing.bodyStarted(0);
    final background = RangeServer(data);
    final p = await next(background);
    await idle();
    expect(background.asked, isEmpty);

    // A player reads the end of some files first, then goes back.
    playing.bodySentToEnd(first);
    clock.advance(const Duration(seconds: 1));
    final second = playing.bodyStarted(50000);
    await idle();
    expect(background.asked, isEmpty);

    // A body that was replaced says nothing.
    playing.bodySentToEnd(first);
    await idle();
    expect(background.asked, isEmpty);

    playing.bodySentToEnd(second);
    await idle();
    await finished(p);
    expect(background.asked, ['0-${_size - 1}']);
    expect(await stored(), data);
    expect(server.asked, isEmpty);
  });

  test('a song played from the store leaves the network free', () async {
    final playing = current()..fromStore = true;
    playing.bodyStarted(0);
    final p = await next(RangeServer(data));
    await idle();
    await finished(p);
    expect(await stored(), data);
  });

  test('a song still being resolved holds it back', () async {
    final resolving = current(opened: false);
    final background = RangeServer(data);
    final p = await next(background);
    await idle();
    expect(background.asked, isEmpty);

    resolving.end();
    await idle();
    await finished(p);
    expect(background.asked, hasLength(1));
  });

  test('stops before the next song is served and keeps what arrived', () async {
    final background = _Stalling(data);
    final p = await next(background);
    await idle();
    while (!background.stalled) {
      await pumpEventQueue();
    }

    p.bodyStarted(0);
    expect(background.closed.isCompleted, isTrue);
    await settleStore(store);
    expect(p.cacheSession!.fillTried, isFalse);
    final kept = store.lookup(songKey)!.ranges.availableEnd(0)!;
    expect(kept, greaterThanOrEqualTo(_stall));
    expect(kept, lessThan(_size));

    // The player asks only for what is missing.
    final body = await playBody(hub, p);
    expect(body.bytes, data);
    expect(server.asked.first, startsWith('$kept-'));
    expect(background.asked, hasLength(1));
  });

  test('nothing while switched off; a change takes effect at once', () async {
    allowed = false;
    final background = _Stalling(data);
    final p = await next(background);
    await idle();
    expect(background.asked, isEmpty);
    expect(clock.pendingTimers, 0);

    allowed = true;
    changes.add(null);
    await pumpEventQueue();
    await idle();
    while (!background.stalled) {
      await pumpEventQueue();
    }

    allowed = false;
    changes.add(null);
    await pumpEventQueue();
    expect(background.closed.isCompleted, isTrue);
    expect(p.cacheSession!.fillTried, isFalse);
  });

  test('a stream the engine drops takes its download with it', () async {
    final unstarted = RangeServer(data);
    (await next(unstarted)).end();
    await idle();
    expect(unstarted.asked, isEmpty);

    final running = _Stalling(data);
    final p = await next(running);
    await idle();
    while (!running.stalled) {
      await pumpEventQueue();
    }
    p.end();
    expect(running.closed.isCompleted, isTrue);
  });

  test('songs skipped past leave no download behind', () async {
    final skipped = RangeServer(data);
    for (var i = 0; i < 20; i++) {
      final p = await next(skipped);
      clock.advance(const Duration(milliseconds: 500));
      p.end();
      await settleStore(store);
    }
    await idle();
    expect(skipped.asked, isEmpty);
    expect(clock.pendingTimers, 0);

    final last = RangeServer(data);
    final p = await next(last);
    await idle();
    await finished(p);
    expect(last.asked, hasLength(1));
  });

  test('a large file is asked for in pieces', () async {
    const large = 9 << 20;
    final file = patternedMp3(large);
    final pauses = Pauses();
    await store.close();
    store = StreamStore(dir, pause: pauses.call, freeSpace: (_) async => null);
    await store.ready;
    server = RangeServer(file);
    hub = CacheHub(server, cacheLimits);
    final background = RangeServer(file);
    final p = await next(background);
    pauses.hits.clear();
    await idle();
    await finished(p);
    // A sync every 2 MiB and a few at the end, not one every MiB.
    expect(pauses.hits.where((s) => s == 'commit.flush').length, lessThan(9));
    expect(background.asked, ['0-${(8 << 20) - 1}', '${8 << 20}-${large - 1}']);
    expect(await stored(), file);
  });

  for (final (name, kind, code) in [
    ('401', RemoteFailureKind.authRequired, 'http-401'),
    ('403', RemoteFailureKind.authRequired, 'http-403'),
    ('404', RemoteFailureKind.track, 'http-404'),
    ('429', RemoteFailureKind.rateLimited, 'http-429'),
    ('a lost network', RemoteFailureKind.offline, 'unreachable'),
  ]) {
    test('$name ends the try and leaves the playback alone', () async {
      final background = RangeServer(data)
        ..failure = RemoteFailure(
          kind,
          origin: const CloudOrigin('uid'),
          sourceName: 'Cloud',
          code: code,
        );
      final p = await next(background);
      await idle();
      await finished(p);
      filler.update();
      await idle();
      expect(background.asked, hasLength(1));
      expect(p.dead, isNull);
      expect(p.fed, isFalse);
      expect(hub.memory.of(p.url), isNull);

      final body = await playBody(hub, p);
      expect(body.cut, isFalse);
      expect(body.bytes, data);
    });
  }

  for (final (name, other) in <(String, Uint8List Function())>[
    ('size', () => patternedMp3(_size + 1)),
    ('start', () => patternedMp3(_size)..[100] ^= 1),
  ]) {
    test('a file of another $name is not stored', () async {
      final p = await next(RangeServer(other()));
      await idle();
      await finished(p);
      expect(await files(dir), isEmpty);
      expect((await playBody(hub, p)).bytes, data);
    });
  }

  test(
    'a server that ignores ranges keeps the copy for the playback',
    () async {
      server.ranges = false;
      final background = RangeServer(data)..ranges = false;
      final p = await next(background);
      await idle();
      await finished(p);
      expect(background.asked, hasLength(1));
      expect(store.lookup(songKey), isNotNull);

      expect((await playBody(hub, p)).bytes, data);
      expect(await stored(), data);
    },
  );

  test('a failed download ahead does not cut the song being heard', () async {
    // From the store as far as the filler cares, so it downloads meanwhile.
    final playing = Playthrough(
      url: 'playing',
      origin: const CloudOrigin('uid'),
      gen: 1,
      itemId: 'playing',
      limits: cacheLimits,
      clock: hub.clock,
      onCut: (_, _, _) {},
      onEnded: (_) {},
    )..fromStore = true;
    playing.cacheSession = CacheSession(
      store,
      StreamKey(StreamRoute.cloud, 'uid', 'playing.mp3'),
      trackUid: 'playing',
    );
    addTearDown(playing.end);
    filler.watch(playing);
    await openFrom(store, hub, playing);
    playing.opened.complete(const OpenDone());
    playing.refs = 1;

    final got = BytesBuilder();
    final done = Completer<void>();
    final body = BodyPump(hub, playing, from: 0, end: _size - 1).stream.listen(
      got.add,
      onError: done.completeError,
      onDone: done.complete,
    )..pause();

    final background = RangeServer(data)
      ..failure = const RemoteFailure(
        RemoteFailureKind.offline,
        origin: CloudOrigin('uid'),
        sourceName: 'Cloud',
      );
    final p = await next(background);
    await idle();
    await finished(p);
    expect(background.asked, hasLength(1));
    expect(playing.dead, isNull);
    expect(got.length, lessThan(_size));

    body.resume();
    await done.future;
    expect(got.takeBytes(), data);
  });

  test('a source that forbids keeping gets no request', () async {
    final background = RangeServer(data);
    await next(background, mayKeep: () async => false);
    await idle();
    expect(background.asked, isEmpty);
  });

  group('a next song short of its last bytes', () {
    const short = 600 << 10;
    final file = patternedMp3(short);

    Future<(Playthrough, RangeServer)> unplayed() async {
      server = RangeServer(file);
      hub = CacheHub(server, cacheLimits);
      final background = RangeServer(file);
      return (await next(background), background);
    }

    Future<void> ended(Playthrough p) async {
      p.end();
      await p.cacheSession!.filled;
      await store.settle();
    }

    test('dropped unplayed is completed while that is allowed', () async {
      final (p, background) = await unplayed();
      await ended(p);
      expect(background.asked, isNotEmpty);
      expect(await stored(), file);
    });

    test('dropped unplayed gets no request while it is not', () async {
      final (p, background) = await unplayed();
      allowed = false;
      await ended(p);
      expect(background.asked, isEmpty);
    });

    test('that was played is completed on any network', () async {
      final (p, background) = await unplayed();
      p.bodyStarted(0);
      allowed = false;
      await ended(p);
      expect(background.asked, isNotEmpty);
      expect(await stored(), file);
    });

    test('unplayed stops when the network changes on the way', () async {
      final (p, background) = await unplayed();
      final gate = Completer<void>();
      background.hold = gate.future;
      p.end();
      while (background.asked.isEmpty) {
        await pumpEventQueue();
      }
      allowed = false;
      gate.complete();
      await p.cacheSession!.filled;
      await store.settle();
      expect(await stored(), isNull);
    });
  });

  group('a song heard to its end', () {
    const long = 3 << 20;
    final big = patternedMp3(long);

    /// Plays the start of a long song and, with [toEnd], its last bytes.
    Future<RangeServer> heard({required bool toEnd}) async {
      server = RangeServer(big);
      hub = CacheHub(server, cacheLimits);
      final background = RangeServer(big);
      final p = cachePlaythrough(store, hub, background: background);
      filler.watch(p);
      await openFrom(store, hub, p);
      p.opened.complete(const OpenDone());
      p.refs = 1;
      await playBody(hub, p, 0, 9999);
      if (toEnd) await playBody(hub, p, long - 1000);
      await settleStore(store);
      p.end();
      await p.cacheSession!.filled;
      expect(background.asked, isEmpty);
      return background;
    }

    test('is completed later, in the background', () async {
      final background = await heard(toEnd: true);
      await idle();
      while (await stored() == null) {
        await pumpEventQueue();
      }
      expect(await stored(), big);
      expect(background.asked, isNotEmpty);
    });

    for (final (name, prepare)
        in <(String, Future<void> Function(CacheSession))>[
          (
            'a flattened stream',
            (s) => s.acceptSlots(
              Uint8List(8),
              total: 100,
              format: 'mov',
              clock: hub.clock,
              answerWithin: cacheLimits.openDeadline,
            ),
          ),
          ('a song that may not be stored', (s) async => s.forbid()),
        ]) {
      test('keeps its turn after $name', () async {
        final background = await heard(toEnd: true);
        final flat = Playthrough(
          url: 'flat',
          origin: const CloudOrigin('uid'),
          gen: 1,
          itemId: 'flat',
          limits: cacheLimits,
          clock: hub.clock,
          onCut: (_, _, _) {},
          onEnded: (_) {},
        );
        flat.cacheSession = CacheSession(
          store,
          StreamKey(StreamRoute.cloud, 'uid', 'flat'),
          trackUid: 'flat',
        );
        await prepare(flat.cacheSession!);
        filler.watch(flat);
        flat.opened.complete(const OpenDone());
        flat.refs = 1;
        flat.bodySentToEnd(flat.bodyStarted(0));
        flat.end();

        await idle();

        expect(background.asked, isNotEmpty);
      });
    }

    test('is left when it was skipped', () async {
      final background = await heard(toEnd: false);
      await idle();
      expect(background.asked, isEmpty);
    });

    test('is left when downloading ahead is not allowed', () async {
      final background = await heard(toEnd: true);
      allowed = false;
      await idle();
      expect(background.asked, isEmpty);
    });
  });
}
