import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/data/remote_open_coordinator.dart'
    show OpenClock;
import 'package:hilody/src/playback/data/stream_cache/cache_session.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:hilody/src/playback/data/stream_proxy/body_pump.dart';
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

import '../../../online/proxy/support/sniff_bytes.dart';

const cacheLimits = ProxyLimits(
  chunkBytes: 4096,
  readBytes: 1024,
  markerScan: 1024,
  maxTagBytes: 2048,
  reconnectDelay: Duration.zero,
  reconnectDelayCap: Duration.zero,
);

/// Stands still until told; short waits end at once, and the one as long as
/// an open is kept for the test to fire.
class TestClock implements OpenClock {
  DateTime time = DateTime(2026);
  final longWaits = <void Function()>[];

  @override
  DateTime now() => time;

  @override
  Timer timer(Duration delay, void Function() callback) {
    if (delay != cacheLimits.openDeadline) {
      return Timer(Duration.zero, callback);
    }
    longWaits.add(callback);
    return Timer(Duration.zero, () {});
  }
}

/// A file behind an opener that serves ranges, or whole when told not to.
class RangeServer implements UpstreamOpener {
  RangeServer(this.data);

  final Uint8List data;
  bool ranges = true;

  /// Sent with every answer.
  String? etag;

  /// Answered to every request instead of the file.
  RemoteFailure? failure;

  /// Answers wait for this.
  Future<void>? hold;

  /// Whether a held request found itself cancelled.
  bool cancelled = false;

  /// From this offset on the network is gone.
  int? offlineFrom;

  /// The next body ends after this many bytes.
  int? breakAfter;

  /// Every body ends after this many bytes.
  int? everyBody;
  TestClock? clock;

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
    if (!(takeRequest?.call() ?? true)) return const Err(unreadable);
    var last = math.min(end ?? data.length - 1, data.length - 1);
    asked.add('$start-$last');
    if (hold case final gate?) {
      await gate;
      cancelled = cancel.isCancelled;
      if (cancelled) return const Err(null);
    }
    if (failure case final refusal?) return Err(refusal);
    if (offlineFrom case final from? when start >= from) {
      clock?.time = clock!.time.add(const Duration(seconds: 4));
      return const Err(
        RemoteFailure(
          RemoteFailureKind.offline,
          origin: CloudOrigin('uid'),
          sourceName: 'Cloud',
          code: 'unreachable',
        ),
      );
    }
    // As a source answers a range past the end (416).
    if (start >= data.length) return const Err(unreadable);
    var stop = ranges ? last + 1 : data.length;
    final from = ranges ? start : 0;
    if (breakAfter case final n?) {
      breakAfter = null;
      stop = from + n;
    }
    if (everyBody case final n?) stop = math.min(stop, from + n);
    final body = RangeBody(data, from, stop, ranges);
    return Ok(ChunkOpen(body, start, last, data.length, target, etag: etag));
  }
}

class RangeBody implements UpstreamBody {
  RangeBody(this.data, this.at, this.stop, this.rangeHonoured);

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

class CacheHub implements StreamHub {
  CacheHub(this.server, this.limits);

  final RangeServer server;
  @override
  final ProxyLimits limits;
  @override
  final TestClock clock = TestClock();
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
Uint8List patternedMp3(int n) {
  final data = mp3Stream(n);
  for (var i = 4096; i < n; i++) {
    data[i] = (i * 7 + (i >> 8)) & 0xff;
  }
  return data;
}

const unreadable = RemoteFailure(
  RemoteFailureKind.track,
  origin: CloudOrigin('uid'),
  sourceName: 'Cloud',
);

final songKey = StreamKey(StreamRoute.cloud, 'uid', 'song.mp3');

/// A playback of the song that a route gave a cache session.
Playthrough cachePlaythrough(
  StreamStore store,
  CacheHub hub, {
  Future<bool> Function()? mayKeep,
  List<RemoteFailure>? cuts,
  UpstreamOpener? background,
}) {
  final p = Playthrough(
    url: 'track',
    origin: const CloudOrigin('uid'),
    gen: 1,
    itemId: 'song',
    limits: hub.limits,
    clock: hub.clock,
    onCut: (_, _, failure) => cuts?.add(failure),
    onEnded: (_) {},
  );
  p.cacheSession = CacheSession(
    store,
    songKey,
    trackUid: 'track',
    mayKeep: mayKeep,
    background: background,
  );
  addTearDown(p.end);
  return p;
}

/// The first request of a route's open.
Future<BodyResult<ChunkResult>> firstChunk(CacheHub hub, Playthrough p) =>
    CachedOpener(p.cacheSession!, hub.server, unreadable).open(
      UpstreamTarget(Uri(), const {}),
      0,
      hub.limits.chunkBytes - 1,
      cancel: p.token,
      deadline: hub.limits.openDeadline,
    );

/// The format check of a route's open, on its first chunk.
Future<OpenOutcome> sniffChunk(
  CacheHub hub,
  Playthrough p,
  ChunkOpen open,
) async {
  final out = await sniffPlaythrough(
    p,
    'Cloud',
    open,
    CachedOpener(p.cacheSession!, hub.server, unreadable),
    hub.limits,
    () => hub.limits.openDeadline,
  );
  await open.handle.close();
  return out;
}

/// Waits for the disk work the store was handed.
Future<void> settleStore(StreamStore store) async {
  // The copy is made on disk: turns of the event loop alone do not wait for
  // it. The second round takes the head queued once the file exists.
  for (var i = 0; i < 2; i++) {
    await pumpEventQueue();
    await store.settle();
  }
}

/// Opens [p] as a route does.
Future<void> openFrom(StreamStore store, CacheHub hub, Playthrough p) async {
  final first = await firstChunk(hub, p);
  expect(first, isA<Ok<ChunkResult, RemoteFailure?>>());
  final open = (first as Ok<ChunkResult, RemoteFailure?>).value as ChunkOpen;
  expect(await sniffChunk(hub, p, open), isA<OpenDone>());
  await settleStore(store);
}

typedef PlayedBody = ({Uint8List bytes, bool cut});

Future<PlayedBody> playBody(
  CacheHub hub,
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
