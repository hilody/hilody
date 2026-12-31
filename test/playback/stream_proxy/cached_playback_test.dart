import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/data/remote_open_coordinator.dart';
import 'package:hilody/src/playback/data/stream_cache/cache_session.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:hilody/src/playback/data/stream_proxy/body_pump.dart';
import 'package:hilody/src/playback/data/stream_proxy/body_stream.dart';
import 'package:hilody/src/playback/data/stream_proxy/cached_opener.dart';
import 'package:hilody/src/playback/data/stream_proxy/failure_memory.dart';
import 'package:hilody/src/playback/data/stream_proxy/network_wake.dart';
import 'package:hilody/src/playback/data/stream_proxy/playthrough.dart';
import 'package:hilody/src/playback/data/stream_proxy/playthrough_sniff.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/data/stream_proxy/stream_hub.dart';
import 'package:hilody/src/playback/data/stream_proxy/upstream_opener.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../../online/proxy/support/sniff_bytes.dart';
import '../stream_cache/store_harness.dart';

const _limits = ProxyLimits(
  chunkBytes: 4096,
  readBytes: 1024,
  markerScan: 1024,
  maxTagBytes: 2048,
  reconnectDelay: Duration.zero,
  reconnectDelayCap: Duration.zero,
);

/// Stands still until told; short waits end at once, and the one as long as
/// an open is kept for the test to fire.
class _Clock implements OpenClock {
  DateTime time = DateTime(2026);
  final longWaits = <void Function()>[];

  @override
  DateTime now() => time;

  @override
  Timer timer(Duration delay, void Function() callback) {
    if (delay != _limits.openDeadline) return Timer(Duration.zero, callback);
    longWaits.add(callback);
    return Timer(Duration.zero, () {});
  }
}

/// A file behind an opener that serves ranges, or whole when told not to.
class _Server implements UpstreamOpener {
  _Server(this.data);

  final Uint8List data;
  bool ranges = true;

  /// The `start-end` of every request.
  final asked = <String>[];

  @override
  Future<BodyResult<ChunkResult>> open(
    UpstreamTarget target,
    int start,
    int? end, {
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  }) async {
    takeRequest?.call();
    final last = math.min(end ?? data.length - 1, data.length - 1);
    asked.add('$start-$last');
    final body = _Body(
      data,
      ranges ? start : 0,
      ranges ? last + 1 : data.length,
      ranges,
    );
    return Ok(ChunkOpen(body, start, last, data.length, target));
  }
}

class _Body implements UpstreamBody {
  _Body(this.data, this.at, this.stop, this.rangeHonoured);

  final Uint8List data;
  int at;
  final int stop;

  @override
  final bool rangeHonoured;
  @override
  int get status => rangeHonoured ? 206 : 200;
  @override
  int get totalLength => data.length;

  @override
  Future<BodyResult<UpstreamRead>> read({
    required int maxBytes,
    required Duration wait,
  }) async {
    final n = math.min(maxBytes, stop - at);
    final bytes = data.sublist(at, at + n);
    at += n;
    return Ok((bytes: bytes, isIdle: false, done: n == 0));
  }

  @override
  Future<void> close() async {}
}

class _Hub implements StreamHub {
  _Hub(this.server, this.limits);

  final _Server server;
  @override
  final ProxyLimits limits;
  @override
  final _Clock clock = _Clock();
  @override
  final memory = FailureMemory();
  @override
  NetworkWake? get wake => null;
  @override
  Future<bool> canServe(String url) async => true;
  @override
  String sourceName(RemoteOrigin origin) => 'Cloud';
  @override
  StreamConnection connectionFor(Playthrough playthrough) =>
      (target: UpstreamTarget(Uri(), const {}), opener: server);
}

/// [n] bytes that start like an mp3 and differ from place to place.
Uint8List _mp3(int n) {
  final data = mp3Stream(n);
  for (var i = 4096; i < n; i++) {
    data[i] = (i * 7 + (i >> 8)) & 0xff;
  }
  return data;
}

final _key = StreamKey(StreamRoute.cloud, 'uid', 'song.mp3');

void main() {
  late Directory dir;
  late StreamStore store;
  late _Server server;
  late _Hub hub;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cached');
    store = StreamStore(dir, freeSpace: (_) async => null);
    await store.ready;
  });
  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  void serve(Uint8List data, [ProxyLimits limits = _limits]) {
    server = _Server(data);
    hub = _Hub(server, limits);
  }

  Playthrough playthrough({Future<bool> Function()? mayKeep}) {
    final p = Playthrough(
      url: 'track',
      origin: const CloudOrigin('uid'),
      gen: 1,
      itemId: 'song',
      limits: hub.limits,
      clock: hub.clock,
      onCut: (_, _, _) {},
      onEnded: (_) {},
    );
    p.cacheSession = CacheSession(
      store,
      _key,
      trackUid: 'track',
      mayKeep: mayKeep,
    );
    addTearDown(p.end);
    return p;
  }

  /// Opens [p] as a route does, from the network.
  Future<void> openFromServer(Playthrough p) async {
    final opener = CachedOpener(p.cacheSession!, server);
    final first = await opener.open(
      UpstreamTarget(Uri(), const {}),
      0,
      hub.limits.chunkBytes - 1,
      cancel: p.token,
      deadline: hub.limits.openDeadline,
    );
    final open = (first as Ok<ChunkResult, RemoteFailure?>).value as ChunkOpen;
    final out = await sniffPlaythrough(
      p,
      'Cloud',
      open,
      opener,
      hub.limits,
      () => hub.limits.openDeadline,
    );
    await open.handle.close();
    expect(out, isA<OpenDone>());
    await pumpEventQueue();
  }

  Future<({Uint8List bytes, bool cut})> play(
    Playthrough p, [
    int from = 0,
    int? end,
  ]) async {
    final got = BytesBuilder();
    var cut = false;
    try {
      final pump = BodyPump(hub, p, from: from, end: end ?? p.total - 1);
      await for (final piece in pump.stream) {
        got.add(piece);
      }
    } on BodyCut {
      cut = true;
    }
    return (bytes: got.takeBytes(), cut: cut);
  }

  /// What the store holds of the whole song, or null.
  Future<List<int>?> stored() async {
    await store.settle();
    final copy = store.lookup(_key);
    if (copy == null || !copy.ranges.covers(copy.info.total)) return null;
    return readAll(store, copy);
  }

  test('a song played through is stored byte for byte', () async {
    serve(_mp3(20000));
    final p = playthrough();
    await openFromServer(p);
    expect((await play(p)).bytes, server.data);
    expect(await stored(), server.data);
  });

  for (final (name, answer) in <(String, Future<bool> Function())>[
    ('refuses', () async => false),
    ('fails', () async => throw StateError('gone')),
    ('never answers', () => Completer<bool>().future),
  ]) {
    test('a source that $name stores nothing and the song plays', () async {
      serve(_mp3(20000));
      final p = playthrough(mayKeep: answer);
      await openFromServer(p);
      // The whole song goes out without waiting for the answer.
      expect((await play(p)).bytes, server.data);
      for (final expire in hub.clock.longWaits) {
        expire();
      }
      await pumpEventQueue();
      p.end();
      await store.settle();
      expect(await files(dir), isEmpty);
    });
  }

  test('bytes played while the source thinks are stored after it', () async {
    serve(_mp3(20000));
    final answer = Completer<bool>();
    final p = playthrough(mayKeep: () => answer.future);
    await openFromServer(p);
    await play(p);
    await store.settle();
    expect(await files(dir), isEmpty);

    answer.complete(true);
    await pumpEventQueue();
    expect(await stored(), server.data);
  });

  test('an answer after the open deadline is too late', () async {
    serve(_mp3(20000));
    final answer = Completer<bool>();
    final p = playthrough(mayKeep: () => answer.future);
    await openFromServer(p);
    hub.clock.longWaits.single();
    await pumpEventQueue();
    answer.complete(true);
    await pumpEventQueue();
    await play(p);
    await store.settle();
    expect(await files(dir), isEmpty);
  });

  test('a file over half the cap is not stored', () async {
    await store.setCap(30000);
    serve(_mp3(20000));
    final p = playthrough();
    await openFromServer(p);
    expect((await play(p)).bytes, server.data);
    await store.settle();
    expect(await files(dir), isEmpty);
  });
}
