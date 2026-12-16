import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../support/manual_open_clock.dart';
import '../../support/async_settle.dart';
import '../../online/proxy/support/pump_harness.dart';
import '../../online/proxy/support/rig_checks.dart';
import '../../online/proxy/support/sniff_bytes.dart';

/// A body that meets a cut upstream reconnects at the byte the client has
/// received, and the client sees the file as if nothing happened.
void main() {
  final pr = PumpHarness();
  final logs = RigLogs();

  setUp(logs.start);
  tearDown(() async {
    await pr.close();
    await logs.stopAndCheckToken(pr.w.token.value);
  });

  const size = 20000;

  /// Requests a clean run makes: the probe and one per chunk after the head.
  int cleanRequests(int head) => 1 + ((size - head) / 4096).ceil();

  void expectServed(Drained got) {
    expect(
      got.cut,
      isFalse,
      reason: 'cut with ${pr.w.cuts.map((c) => c.failure.code)}',
    );
    expect(sha256.convert(got.bytes), sha256.convert(pr.body));
  }

  void expectNoRecord(Uri u) {
    expect(pr.w.failureOf(u), isNull);
    expect(pr.w.cuts, isEmpty);
  }

  group('limits that notice a stall at once', () {
    setUp(() => pr.start(data: mp3Stream(size), limits: stallLimits));

    test('a body that ends early reconnects at the bytes received', () async {
      final u = await pr.opened();
      final h = pr.headOf(u);
      final before = pr.w.fixture.requests.length;
      pr.w.fixture
        ..omitLength = true
        ..shortBodyBytes = 1500;
      final done = pr.drain(pr.pumpOf(u));
      await until(() => pr.w.fixture.requests.length > before);
      pr.w.fixture
        ..shortBodyBytes = null
        ..omitLength = false;
      expectServed(await done);
      expectNoRecord(u);
      // One extra request, and it starts where the client's bytes ended.
      expect(pr.ranges(), hasLength(cleanRequests(h) + 1));
      expect(pr.ranges(), contains(startsWith('bytes=${h + 1500}-')));
    });

    test('an unreachable network for a while is no failure', () async {
      final u = await pr.opened();
      pr.w.dialer.refuseConnect = true;
      final done = pr.drain(pr.pumpOf(u));
      // The network is back after a few refused dials, whatever the time.
      await until(() => pr.w.dialer.refused >= 3);
      pr.w.dialer.refuseConnect = false;
      expectServed(await done);
      expectNoRecord(u);
    });

    test('an undeclared server a redirect leads to serves the song', () async {
      pr.w.fixture.redirect('/a.mp3', 'https://other.example.test/edge1');
      final u = await pr.opened();
      expectServed(await pr.drain(pr.pumpOf(u)));
      expectNoRecord(u);
      // Later chunks go straight to the server the redirect led to.
      final paths = pr.w.fixture.requests.map((r) => r.path).toList();
      expect(paths.where((p) => p == '/a.mp3'), hasLength(1));
    });

    test('a server that died is replaced through the stream URL', () async {
      pr.w.fixture.redirect('/a.mp3', 'https://other.example.test/edge1');
      final u = await pr.opened();
      // From now on the first server leads nowhere (its certificate is
      // refused) and the stream URL names another one.
      pr.w.fixture
        ..redirect('/edge1', 'https://nocert.example.test/dead')
        ..redirect('/a.mp3', 'https://cdn.example.test/edge2');
      expectServed(await pr.drain(pr.pumpOf(u)));
      expectNoRecord(u);
      expect(pr.w.fixture.requests.last.path, '/edge2');
    });

    test('a stall reconnects', () async {
      final u = await pr.opened();
      final before = pr.w.fixture.requests.length;
      pr.w.fixture.stallAfter = 100;
      final done = pr.drain(pr.pumpOf(u));
      await until(() => pr.w.fixture.requests.length > before);
      pr.w.fixture.stallAfter = null;
      expectServed(await done);
      expectNoRecord(u);
    });

    test('an upstream that ends every chunk early still serves it', () async {
      final u = await pr.opened();
      pr.w.fixture
        ..omitLength = true
        ..shortBodyBytes = 2000;
      expectServed(await pr.drain(pr.pumpOf(u)));
      expectNoRecord(u);
    });

    test('one 5xx is retried', () async {
      final u = await pr.opened();
      pr.w.fixture.failStatus(503, times: 1);
      expectServed(await pr.drain(pr.pumpOf(u)));
      expectNoRecord(u);
    });

    test('a 5xx on every try ends as the track failure http-503', () async {
      final u = await pr.opened();
      pr.w.fixture.failStatus(503);
      final before = pr.w.fixture.requests.length;
      final got = await pr.drain(pr.pumpOf(u));
      expect(got.cut, isTrue);
      pr.expectCut(u, code: 'http-503', kind: RemoteFailureKind.track);
      // It retried, within the request budget.
      expect(pr.w.fixture.requests.length - before, greaterThan(1));
    });

    test('the record exists before the response ends short', () async {
      final u = await pr.opened();
      pr.w.fixture.failStatus(503);
      final seen = Completer<RemoteFailure?>();
      pr
          .pumpOf(u)
          .stream
          .listen(
            (_) {},
            onError: (Object _) => seen.complete(pr.w.failureOf(u)),
          );
      expect((await seen.future)?.code, 'http-503');
    });
  });

  group('a long pause', () {
    test(
      'opens no connection while paused and keeps the deadline fresh',
      () async {
        await pr.start(
          data: mp3Stream(size),
          limits: manualLimits,
          clock: ManualOpenClock(),
        );
        final u = await pr.opened();
        final h = pr.headOf(u);
        final pump = pr.pumpOf(u);
        final got = BytesBuilder(copy: false);
        final finished = Completer<void>();
        final atBoundary = Completer<void>();
        late final StreamSubscription<List<int>> sub;
        sub = pump.stream.listen(
          (c) {
            got.add(c);
            if (!atBoundary.isCompleted && got.length >= h + 4096) {
              sub.pause();
              atBoundary.complete();
            }
          },
          onError: (Object e) => finished.completeError(e),
          onDone: finished.complete,
        );
        await atBoundary.future;
        final requests = pr.w.fixture.requests.length;
        // reuse-ok: test-real-sleep: negative-wait: no new upstream request may appear while the pump is idle; the check follows
        await Future<void>.delayed(const Duration(milliseconds: 50));
        pr.w.manual.advance(const Duration(minutes: 10));
        expect(pr.w.fixture.requests.length, requests, reason: 'idle upstream');
        sub.resume();
        await finished.future;
        expect(sha256.convert(got.takeBytes()), sha256.convert(pr.body));
        expect(pr.w.fixture.requests.length, greaterThan(requests));
        expectNoRecord(u);
      },
    );
  });
}
