import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_segment_store.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_timing.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';

import '../../../support/async_settle.dart';

/// A scripted origin: every fetch of k waits on [gates][k] when set.
class FakeOrigin {
  final starts = <int>[];
  final tokens = <int, CancelToken>{};
  final gates = <int, Completer<void>>{};
  var size = 100;
  SegmentRead? fail;

  Future<SegmentRead> fetch(
    int k, {
    required CancelToken cancel,
    bool Function()? takeRequest,
  }) async {
    starts.add(k);
    tokens[k] = cancel;
    await gates[k]?.future;
    final f = fail;
    if (f != null) return f;
    return SegmentOk(Uint8List(size));
  }
}

void main() {
  late FakeOrigin origin;
  late CancelToken parent;
  SegmentStore make([ProxyLimits limits = const ProxyLimits()]) =>
      SegmentStore(origin.fetch, limits, parent);

  setUp(() {
    origin = FakeOrigin();
    parent = CancelToken();
  });

  test('two demands of one segment make one upstream fetch', () async {
    final store = make();
    origin.gates[3] = Completer<void>();
    final a = store.demand(3);
    final b = store.demand(3);
    origin.gates[3]!.complete();
    expect(await a, isA<SegmentOk>());
    expect(await b, isA<SegmentOk>());
    expect(origin.starts, [3]);
    expect(await store.demand(3), isA<SegmentOk>());
    expect(origin.starts, [3], reason: 'kept segment served from memory');
  });

  test('keeps the last three segments (LRU by count)', () async {
    final store = make();
    for (final k in [0, 1, 2]) {
      await store.demand(k);
    }
    await store.demand(0); // 0 is now the most recent
    await store.demand(3); // evicts 1
    expect(store.keptCount, 3);
    expect(store.has(1), isFalse);
    expect(store.has(0), isTrue);
    await store.demand(1);
    expect(origin.starts, [0, 1, 2, 3, 1]);
  });

  test('keeps at most 24 MiB (LRU by bytes)', () async {
    origin.size = 10 * 1024 * 1024;
    final store = make();
    for (final k in [0, 1, 2]) {
      await store.demand(k);
    }
    expect(store.keptBytes, lessThanOrEqualTo(24 * 1024 * 1024));
    expect(store.keptCount, 2);
    expect(store.has(0), isFalse);
  });

  test('a demand over the fetch limit cancels the oldest idle fetch', () async {
    final store = make();
    for (final k in [0, 1, 2]) {
      origin.gates[k] = Completer<void>();
      store.prefetch(k);
    }
    await Future<void>.delayed(Duration.zero);
    expect(store.inFlight, 3);
    origin.gates[3] = Completer<void>();
    final waiting = store.demand(3);
    await Future<void>.delayed(Duration.zero);
    expect(origin.tokens[0]!.isCancelled, isTrue);
    expect(origin.tokens[1]!.isCancelled, isFalse);
    expect(origin.tokens[3]!.isCancelled, isFalse);
    origin.gates[3]!.complete();
    expect(await waiting, isA<SegmentOk>());
    for (final g in origin.gates.values) {
      if (!g.isCompleted) g.complete();
    }
  });

  test('a prefetch does not push out a fetch a body awaits', () async {
    final store = make();
    for (final k in [0, 1, 2]) {
      origin.gates[k] = Completer<void>();
    }
    final waits = [
      for (final k in [0, 1, 2]) store.demand(k),
    ];
    await Future<void>.delayed(Duration.zero);
    store.prefetch(3);
    await Future<void>.delayed(Duration.zero);
    expect(origin.starts, [0, 1, 2], reason: 'no room: prefetch stays out');
    for (final g in origin.gates.values) {
      g.complete();
    }
    await Future.wait(waits);
  });

  test('a failed prefetch is dropped and a later demand refetches', () async {
    final store = make();
    origin.fail = SegmentCut(
      failureOfRefusal(
        ProxyRefusal.badAnswer,
        installId: 'plugin-x',
        sourceName: 'Test',
      ),
      gen: 1,
    );
    store.prefetch(5);
    await until(
      () => origin.starts.isNotEmpty && store.inFlight == 0,
      what: 'the failed prefetch to be dropped',
    );
    expect(store.keptCount, 0);
    expect(store.inFlight, 0);
    origin.fail = null;
    expect(await store.demand(5), isA<SegmentOk>());
    expect(origin.starts, [5, 5]);
  });

  test('a demand after dispose is a silent cut', () async {
    final store = make()..dispose();
    final r = await store.demand(0);
    expect(r, isA<SegmentCut>());
    expect((r as SegmentCut).failure, isNull);
    expect(origin.starts, isEmpty);
  });

  test('dispose cancels fetches and drops results that arrive later', () async {
    final store = make();
    origin.gates[0] = Completer<void>();
    final waiting = store.demand(0);
    await Future<void>.delayed(Duration.zero);
    store.dispose();
    expect(origin.tokens[0]!.isCancelled, isTrue);
    origin.gates[0]!.complete();
    final r = await waiting;
    expect(r, isA<SegmentCut>());
    expect(store.keptCount, 0);
  });

  test('a body that gives up leaves the fetch for the next demand', () async {
    final store = make();
    origin.gates[0] = Completer<void>();
    final body = CancelToken();
    final first = store.demand(0, giveUp: body);
    await Future<void>.delayed(Duration.zero);
    body.cancel();
    expect(((await first) as SegmentCut).failure, isNull);
    final second = store.demand(0);
    origin.gates[0]!.complete();
    expect(await second, isA<SegmentOk>());
    expect(origin.starts, [0], reason: 'the same fetch served both');
  });

  test('fetch tokens leave no listener on the playthrough token', () async {
    final store = make();
    for (var k = 0; k < 100; k++) {
      await store.demand(k);
    }
    expect(parent.listenerCount, 0);
    expect(store.inFlight, 0);
  });

  test('bodies start as opening, then next slot, then seek', () {
    final store = make();
    expect(store.startKind(0), HlsStartKind.opening);
    expect(store.startKind(1), HlsStartKind.next);
    expect(store.startKind(1), HlsStartKind.next);
    expect(store.startKind(4), HlsStartKind.seek);
    expect(store.startKind(2), HlsStartKind.seek);
  });

  test('a fetch that throws becomes the cut with its generation', () async {
    final failure = failureOfRefusal(
      ProxyRefusal.badAnswer,
      installId: 'plugin-x',
      sourceName: 'Test',
    );
    final store = SegmentStore(
      (k, {required cancel, takeRequest}) async => throw StateError('boom'),
      const ProxyLimits(),
      parent,
      onThrow: () => SegmentCut(failure, gen: 4),
    );
    final r = await store.demand(0);
    expect((r as SegmentCut).failure, same(failure));
    expect(r.gen, 4);
    expect(store.inFlight, 0);
  });
}
