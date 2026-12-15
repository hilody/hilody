import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import '../../support/async_settle.dart';
import 'support/pump_harness.dart';
import 'support/rig_checks.dart';
import 'support/sniff_bytes.dart';

/// Limits of [pumpLimits] with a start-lost time a test can wait for.
const _limits = ProxyLimits(
  chunkBytes: 4096,
  readBytes: 1024,
  markerScan: 1024,
  maxTagBytes: 2048,
  minChunkProgress: 1024,
  stall: Duration(milliseconds: 200),
  headKeep: Duration(milliseconds: 300),
  gateReuse: Duration.zero,
  demandBudget: Duration(seconds: 5),
  refreshReserve: Duration(milliseconds: 50),
  reconnectDelay: Duration(milliseconds: 5),
  reconnectDelayCap: Duration(milliseconds: 20),
  startLostAfter: Duration(milliseconds: 300),
);

SocketException _errno(int code) =>
    SocketException('x', osError: OSError('x', code));

/// A song that gets no byte from upstream after its first window: the
/// playback port can say so (`startLost`) while the body goes on retrying.
void main() {
  final pr = PumpHarness();
  final logs = RigLogs();

  setUp(() async {
    logs.start();
    await pr.start(data: mp3Stream(20000), limits: _limits);
  });
  tearDown(() async {
    await pr.close();
    await logs.stopAndCheckToken(pr.w.token.value);
  });

  test('no route for the whole time: lost, body not cut, no record', () async {
    final u = await pr.opened();
    expect(pr.w.startLost(u), isNull);
    pr.w.dialer.dialError = _errno(101);
    final done = pr.drain(pr.pumpOf(u));
    await until(() => pr.w.dialer.refused >= 1, what: 'the first refused dial');
    expect(pr.w.startLost(u), isNull, reason: 'not before the time');
    await until(() => pr.w.startLost(u) != null, what: 'start lost');
    final f = pr.w.startLost(u)!;
    expect(f.kind, RemoteFailureKind.offline);
    expect(pr.w.failureOf(u), isNull);
    expect(pr.w.cuts, isEmpty);
    // The network is back: the song is served whole, nothing is asked.
    pr.w.dialer.dialError = null;
    final got = await done;
    expect(got.cut, isFalse);
    expect(sha256.convert(got.bytes), sha256.convert(pr.body));
    expect(pr.w.startLost(u), isNull);
  });

  test('the network back before the time: never lost', () async {
    final u = await pr.opened();
    pr.w.dialer.dialError = _errno(101);
    final done = pr.drain(pr.pumpOf(u));
    await until(() => pr.w.dialer.refused >= 3, what: 'a few refused dials');
    pr.w.dialer.dialError = null;
    expect((await done).cut, isFalse);
    expect(pr.w.startLost(u), isNull);
    expect(pr.w.failureOf(u), isNull);
  });

  test('a refusal (errno 111) is not unreachable: never lost', () async {
    final u = await pr.opened();
    pr.w.dialer.dialError = _errno(111);
    final done = pr.drain(pr.pumpOf(u));
    await until(() => pr.w.dialer.refused >= 5, what: 'refused dials');
    // reuse-ok: test-real-sleep: negative-wait: a late answer would need the start-lost time to pass; nothing positive to wait for
    await Future<void>.delayed(_limits.startLostAfter * 2);
    expect(pr.w.startLost(u), isNull);
    // The request budget may be spent by now: only the end of the body is
    // awaited, its outcome is not the point.
    pr.w.dialer.dialError = null;
    await done;
  });

  test('a client pause is not part of the span', () async {
    final u = await pr.opened();
    pr.w.dialer.dialError = _errno(101);
    final events = <List<int>>[];
    final sub = pr.pumpOf(u).stream.listen(events.add, onError: (Object _) {});
    await until(() => pr.w.dialer.refused >= 1, what: 'the first refused dial');
    sub.pause();
    // reuse-ok: test-real-sleep: negative-wait: the span only grows with time; nothing positive to wait for
    await Future<void>.delayed(_limits.startLostAfter * 2);
    final before = pr.w.dialer.refused;
    sub.resume();
    await until(() => pr.w.dialer.refused > before, what: 'a try after resume');
    expect(pr.w.startLost(u), isNull, reason: 'the pause counted as time');
    pr.w.dialer.dialError = null;
    await sub.cancel();
  });
}
