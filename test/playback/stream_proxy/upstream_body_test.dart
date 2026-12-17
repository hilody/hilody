import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/data/remote_open_coordinator.dart';
import 'package:hilody/src/playback/data/stream_proxy/body_pump.dart';
import 'package:hilody/src/playback/data/stream_proxy/failure_memory.dart';
import 'package:hilody/src/playback/data/stream_proxy/network_wake.dart';
import 'package:hilody/src/playback/data/stream_proxy/playthrough.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/data/stream_proxy/stream_cache.dart';
import 'package:hilody/src/playback/data/stream_proxy/stream_hub.dart';
import 'package:hilody/src/playback/data/stream_proxy/upstream_opener.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

class _Cache extends NoStreamCache {
  final calls = <String>[];
  Uint8List? hit;

  @override
  Uint8List? lookup(Object key, int offset) {
    calls.add('lookup $offset');
    return hit ?? super.lookup(key, offset);
  }

  @override
  void offer(Object key, int offset, Uint8List bytes) {
    calls.add('offer $offset $bytes');
    super.offer(key, offset, bytes);
  }
}

class _Clock implements OpenClock {
  DateTime _now = DateTime(2026);
  @override
  DateTime now() => _now;
  void advance(Duration by) => _now = _now.add(by);
  @override
  Timer timer(Duration delay, void Function() callback) =>
      Timer(Duration.zero, callback);
}

class _Hub implements StreamHub, UpstreamOpener {
  _Hub({int readBytes = 2, OpenClock? clock, Duration? demandBudget})
    : clock = clock ?? const SystemOpenClock(),
      limits = ProxyLimits(
        chunkBytes: 4,
        readBytes: readBytes,
        markerScan: 2,
        minChunkProgress: 1,
        demandBudget: demandBudget ?? const Duration(seconds: 40),
        reconnectDelay: Duration.zero,
        reconnectDelayCap: Duration.zero,
      );
  @override
  final ProxyLimits limits;
  @override
  final OpenClock clock;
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
      (target: UpstreamTarget(Uri(), const {}), opener: this);

  final cache = _Cache();
  bool honoursRange = true;
  UpstreamBody Function(int start)? makeBody;
  final opens = <int>[];
  final cuts = <RemoteFailure>[];
  late final p = Playthrough(
    url: 'track',
    origin: const CloudOrigin('uid'),
    gen: 1,
    itemId: 'song',
    limits: limits,
    clock: clock,
    cache: cache,
    onCut: (_, _, failure) => cuts.add(failure),
    onEnded: (_) {},
  )..total = 12;

  @override
  Future<BodyResult<ChunkResult>> open(
    UpstreamTarget target,
    int start,
    int? end, {
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  }) async {
    opens.add(start);
    final body =
        makeBody?.call(start) ??
        _Bytes(honoursRange ? start : 0, p.total, honoursRange);
    return Ok(ChunkOpen(body, start, end!, p.total, target));
  }

  Future<List<int>> play(int from, int end) => BodyPump(
    this,
    p,
    from: from,
    end: end,
  ).stream.expand((bytes) => bytes).toList();
}

class _ScriptedBody implements UpstreamBody {
  _ScriptedBody(this.totalLength, this.reads);
  @override
  final int totalLength;
  final List<Future<BodyResult<UpstreamRead>> Function()> reads;
  var _index = 0;
  @override
  int get status => 200;
  @override
  bool get rangeHonoured => false;
  @override
  Future<BodyResult<UpstreamRead>> read({
    required int maxBytes,
    required Duration wait,
  }) {
    final step = _index < reads.length ? reads[_index++] : null;
    if (step != null) return step();
    return Future.value(Ok((bytes: Uint8List(0), isIdle: false, done: true)));
  }

  @override
  Future<void> close() async {}
}

class _Bytes implements UpstreamBody {
  _Bytes(this.offset, this.totalLength, this.rangeHonoured);
  static final _pattern = Uint8List.fromList(
    List.generate(65536 + 256, (i) => i % 256),
  );
  int offset;
  @override
  final int totalLength;
  @override
  int get status => rangeHonoured ? 206 : 200;
  @override
  final bool rangeHonoured;
  @override
  Future<BodyResult<UpstreamRead>> read({
    required int maxBytes,
    required Duration wait,
  }) async {
    final size = math.min(totalLength - offset, maxBytes);
    final bytes = Uint8List.sublistView(
      _pattern,
      offset % 256,
      offset % 256 + size,
    );
    offset += size;
    return Ok((bytes: bytes, isIdle: false, done: size == 0));
  }

  @override
  Future<void> close() async {}
}

void main() {
  test(
    'no-op cache looks up each chunk and receives each read once at its offset',
    () async {
      final hub = _Hub();
      expect(await hub.play(2, 6), [2, 3, 4, 5, 6]);
      expect(hub.cache.calls, [
        'lookup 2',
        'offer 2 [2, 3]',
        'offer 4 [4, 5]',
        'lookup 6',
        'offer 6 [6]',
      ]);
      expect(hub.opens, [2, 6]);
      expect(await hub.play(2, 3), [2, 3]);
      expect(hub.opens, [2, 6, 2]);
      hub.cache.hit = Uint8List.fromList([8, 9, 10]);
      expect(await hub.play(8, 9), [8, 9]);
      expect(hub.opens, [2, 6, 2]);
    },
  );
  test(
    'one full GET crosses chunk boundaries and a seek reopens at zero',
    () async {
      final hub = _Hub()..honoursRange = false;
      expect(await hub.play(0, 11), List.generate(12, (i) => i));
      expect(hub.opens, [0]);
      expect(await hub.play(5, 9), [5, 6, 7, 8, 9]);
      expect(hub.opens, [0, 5]);
      expect(hub.cuts, isEmpty);
    },
  );

  test('a sequential seek can discard exactly 32 MiB', () async {
    final hub = _Hub(readBytes: 65536)..honoursRange = false;
    const from = 32 * 1024 * 1024;
    hub.p.total = from + 5;
    expect(await hub.play(from, from + 2), [0, 1, 2]);
    expect(hub.cuts, isEmpty);
  });

  test(
    'a full GET refuses a seek past 32 MiB without retiring the track',
    () async {
      final hub = _Hub(readBytes: 65536)..honoursRange = false;
      const from = 32 * 1024 * 1024 + 1;
      hub.p.total = from + 5;
      await expectLater(hub.play(from, from + 2), throwsA(isA<BodyCut>()));
      expect(hub.cuts.single.code, 'seek-unsupported');
      expect(hub.cuts.single.origin, const CloudOrigin('uid'));
      expect(hub.p.dead, isNull);
      expect(await hub.play(1, 3), [1, 2, 3]);
    },
  );

  test('a sequential seek that goes idle while discarding cuts as seek-unsupported without retry', () async {
    final hub = _Hub()
      ..honoursRange = false
      ..makeBody = (_) => _ScriptedBody(12, [
        () async =>
            Ok((bytes: Uint8List.fromList([0, 1]), isIdle: false, done: false)),
        () async => Ok((bytes: Uint8List(0), isIdle: true, done: false)),
      ]);
    await expectLater(hub.play(6, 9), throwsA(isA<BodyCut>()));
    expect(hub.opens, [6]);
    expect(hub.cuts, hasLength(1));
    expect(hub.cuts.single.code, 'seek-unsupported');
    expect(hub.p.dead, isNull);
  });

  test('a sequential seek that passes the silence deadline while discarding cuts as seek-unsupported without retry', () async {
    final clock = _Clock();
    final hub = _Hub(clock: clock, demandBudget: const Duration(seconds: 5))
      ..honoursRange = false
      ..makeBody = (_) => _ScriptedBody(12, [
        () async {
          clock.advance(const Duration(seconds: 6));
          return Ok((
            bytes: Uint8List.fromList([0, 1]),
            isIdle: false,
            done: false,
          ));
        },
      ]);
    await expectLater(hub.play(6, 9), throwsA(isA<BodyCut>()));
    expect(hub.opens, [6]);
    expect(hub.cuts, hasLength(1));
    expect(hub.cuts.single.code, 'seek-unsupported');
    expect(hub.p.dead, isNull);
  });

  test('a sequential seek that hits EOF while discarding cuts as seek-unsupported without retry', () async {
    final hub = _Hub()
      ..honoursRange = false
      ..makeBody = (_) => _ScriptedBody(12, [
        () async =>
            Ok((bytes: Uint8List.fromList([0, 1]), isIdle: false, done: false)),
        () async => Ok((bytes: Uint8List(0), isIdle: false, done: true)),
      ]);
    await expectLater(hub.play(6, 9), throwsA(isA<BodyCut>()));
    expect(hub.opens, [6]);
    expect(hub.cuts, hasLength(1));
    expect(hub.cuts.single.code, 'seek-unsupported');
    expect(hub.p.dead, isNull);
  });
}
