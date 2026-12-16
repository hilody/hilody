import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';

import '../../online/proxy/support/pump_harness.dart';
import '../../online/proxy/support/rig_checks.dart';
import '../../online/proxy/support/sniff_bytes.dart';

import '../../support/async_settle.dart';

void main() {
  final pr = PumpHarness();

  final logs = RigLogs();

  setUp(logs.start);
  tearDown(() async {
    await pr.close();
    await logs.stopAndCheckToken(pr.w.token.value);
  });

  group('cancel and backpressure', () {
    test(
      'the client cancels mid-body: upstream closes, nothing recorded',
      () async {
        // A cancel test, not a stall test: the stall is long, a cut fails fast.
        await pr.start(
          data: mp3Stream(20000),
          limits: const ProxyLimits(
            chunkBytes: 4096,
            readBytes: 1024,
            markerScan: 1024,
            maxTagBytes: 2048,
            minChunkProgress: 1024,
            stall: Duration(seconds: 5),
            gateReuse: Duration.zero,
          ),
        );
        pr.w.fixture
          ..piece = 512
          ..pauseBetweenPieces = const Duration(milliseconds: 20);
        final u = await pr.opened();
        var closed = 0;
        final pump = pr.pumpOf(u, onClosed: () => closed++);
        final first = Completer<void>();
        var seen = 0;
        final sub = pump.stream.listen(
          (c) {
            seen += c.length;
            if (seen > 2048 && !first.isCompleted) first.complete();
          },
          onError: (Object e) {
            if (!first.isCompleted) first.completeError(StateError('cut: $e'));
          },
        );
        await first.future;
        await sub.cancel();
        // The cancel landed mid-body: the first bytes come from the held
        // head, the rest is still to come from upstream.
        expect(seen, lessThan(20000), reason: 'the body was not over yet');
        final requestsAtCancel = pr.w.fixture.requests.length;
        await until(
          () => pr.w.dialer.openSockets == 0,
          what: 'the upstream socket closed after the cancel',
        );
        expect(pr.w.dialer.openSockets, 0);
        // These two checks prove the cleanup after a cancel (no socket left,
        // at most the one in-flight request): they are not what catches a
        // pump that ignores the cancel. That is `closed == 1` below: without
        // the cancel hook the body is never reported over.
        expect(
          pr.w.fixture.requests.length,
          lessThanOrEqualTo(requestsAtCancel + 1),
          reason: 'no chunk was asked for after the cancel',
        );
        expect(closed, 1);
        expect(pr.w.failureOf(u), isNull);
        expect(pr.w.cuts, isEmpty);
      },
    );

    test(
      'cancel while a chunk head is held: closed, no later request',
      () async {
        await pr.start();
        final u = await pr.opened();
        pr.w.fixture
          ..holdHead = Completer<void>()
          ..holdFromIndex = 1;
        final pump = pr.pumpOf(u);
        final sub = pump.stream.listen((_) {});
        await until(() => pr.w.fixture.requests.length == 2);
        await sub.cancel();
        pr.w.fixture.holdHead!.complete();
        // reuse-ok: test-real-sleep: negative-wait: a request after the cancel (the released head) would need time to be sent
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(pr.w.fixture.requests.length, 2);
        expect(pr.w.dialer.openSockets, 0);
        expect(pr.w.failureOf(u), isNull);
      },
    );

    test('a paused client stops the reads', () async {
      await pr.start(
        limits: const ProxyLimits(
          chunkBytes: 1 << 20,
          readBytes: 16 * 1024,
          markerScan: 1024,
          maxTagBytes: 2048,
          minChunkProgress: 1024,
          gateReuse: Duration.zero,
        ),
        data: mp3Stream(4 << 20),
      );
      final u = await pr.opened();
      final pump = pr.pumpOf(u);
      var seen = 0;
      final first = Completer<void>();
      final sub = pump.stream.listen((c) {
        seen += c.length;
        if (seen > 64 * 1024 && !first.isCompleted) first.complete();
      });
      await first.future;
      sub.pause();
      // reuse-ok: test-real-sleep: setup: lets the one read already in flight at pause time land before the byte count is taken
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final at = seen;
      final requests = pr.w.fixture.requests.length;
      // reuse-ok: test-real-sleep: negative-wait: a read while paused would need time to arrive; nothing positive to wait for
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(seen, at, reason: 'bytes arrived while paused');
      expect(pr.w.fixture.requests.length, requests);
      // What is held is one read, not the chunk: the pump did not run ahead.
      final tail = Completer<Uint8List>();
      final rest = BytesBuilder(copy: false);
      sub
        ..onData((c) => rest.add(c))
        ..onDone(() => tail.complete(rest.takeBytes()))
        ..resume();
      final tailBytes = await tail.future;
      expect(seen + tailBytes.length, pr.body.length);
    });
  });
}
