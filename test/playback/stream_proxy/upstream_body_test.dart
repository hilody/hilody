import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/playback/data/remote_open_coordinator.dart';
import 'package:kanaru/src/playback/data/stream_proxy/body_pump.dart';
import 'package:kanaru/src/playback/data/stream_proxy/failure_memory.dart';
import 'package:kanaru/src/playback/data/stream_proxy/network_wake.dart';
import 'package:kanaru/src/playback/data/stream_proxy/playthrough.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:kanaru/src/playback/data/stream_proxy/stream_cache.dart';
import 'package:kanaru/src/playback/data/stream_proxy/stream_hub.dart';
import 'package:kanaru/src/playback/data/stream_proxy/upstream_opener.dart';
import 'package:kanaru/src/playback/domain/remote_origin.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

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

class _Hub implements StreamHub, UpstreamOpener {
  @override
  final limits = const ProxyLimits(
    chunkBytes: 4,
    readBytes: 2,
    markerScan: 2,
    minChunkProgress: 1,
  );
  @override
  final clock = const SystemOpenClock();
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
    return Ok(ChunkOpen(_Bytes(start, p.total), start, end!, p.total, target));
  }

  Future<List<int>> play(int from, int end) => BodyPump(
    this,
    p,
    from: from,
    end: end,
  ).stream.expand((bytes) => bytes).toList();
}

class _Bytes implements UpstreamBody {
  _Bytes(this.offset, this.totalLength);
  int offset;
  @override
  final int totalLength;
  @override
  int get status => 206;
  @override
  bool get rangeHonoured => true;
  @override
  Future<BodyResult<UpstreamRead>> read({
    required int maxBytes,
    required Duration wait,
  }) async {
    final size = math.min(totalLength - offset, maxBytes);
    final bytes = Uint8List.fromList(
      List.generate(size, (i) => (offset + i) % 256),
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
}
