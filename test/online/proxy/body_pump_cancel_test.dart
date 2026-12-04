import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/proxy_limits.dart';

import 'support/pump_harness.dart';
import 'support/rig_checks.dart';
import 'support/sniff_bytes.dart';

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
        // Wait until the body is on an upstream chunk.
        for (var i = 0; i < 100 && pr.w.dialer.openSockets == 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        await sub.cancel();
        for (var i = 0; i < 10 && pr.w.dialer.openSockets > 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(pr.w.dialer.openSockets, 0);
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
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final at = seen;
      final requests = pr.w.fixture.requests.length;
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
