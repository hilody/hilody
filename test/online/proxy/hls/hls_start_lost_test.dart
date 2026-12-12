import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../../playback/support/manual_open_clock.dart';
import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/hls_pump_support.dart';
import 'support/hls_rig.dart';

SocketException _errno(int code) =>
    SocketException('x', osError: OSError('x', code));

/// HLS: while the song is not open a segment that cannot be fetched cuts the
/// body after two tries and records; mpv asks again from the same byte. The
/// times belong to the playthrough, so the second ask does not start the
/// count over. Once segments were delivered a gap is ridden out for 40 s.
void main() {
  late HlsRig rig;
  late ManualOpenClock clock;
  final logs = RigLogs();
  setUp(() async {
    logs.start();
    clock = ManualOpenClock();
    rig = await HlsRig.start(
      segments: 6,
      limits: hlsManualLimits,
      clock: clock,
    );
  });
  tearDown(() async {
    await rig.close();
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  Future<({Uint8List bytes, bool cut})> body(Uri u, int from, int end) =>
      drainOnWaits(pumpFor(rig, u, from, end), clock, logs, rig.w.limits);

  /// Plays slots [from]..[to] whole.
  Future<void> play(Uri u, int from, int to) async {
    final l = layoutFor(rig, u);
    for (var k = from; k <= to; k++) {
      final r = await body(u, l.slotStart(k), l.slotStart(k + 1) - 1);
      expect(r.cut, isFalse);
    }
  }

  /// Segment 0 has landed, the way it does for an entry opened ahead.
  Future<void> segmentZeroLanded(Uri u) => until(
    () => rig.w.playthroughs.lookup(rig.w.key(u))!.segments!.has(0),
    what: 'the open prefetch of segment 0',
  );

  /// The song again from byte 0, the way mpv asks after a repeat, with
  /// [gap] of clock between the two asks.
  Future<void> twoBodiesFromStart(Uri u, Duration gap) async {
    final end = layoutFor(rig, u).slotStart(0) + 99;
    await body(u, 0, end);
    clock.advance(gap);
    await body(u, 0, end);
  }

  Future<void> twoBodiesAt(Uri u, int slot) async {
    final from = layoutFor(rig, u).slotStart(slot);
    await body(u, from, from + 99);
    await body(u, from, from + 99);
  }

  test('bodies cut by a gap without end: lost across two bodies', () async {
    final u = await rig.opened();
    await segmentZeroLanded(u);
    final l = layoutFor(rig, u);
    rig.up.sockets.dialError = _errno(101);
    final from = l.slotStart(1);
    final first = await body(u, from, from + 99);
    expect(first.cut, isTrue, reason: 'two tries, then mpv asks again');
    expect(rig.w.startLost(u), isNull, reason: 'one body is 0.5 s of tries');
    clock.advance(const Duration(milliseconds: 2500));
    final second = await body(u, from, from + 99);
    expect(second.cut, isTrue);
    expect(rig.w.startLost(u), isNotNull);
  });

  test('a gap that ends: served, no record, never lost', () async {
    final u = await rig.opened();
    final l = layoutFor(rig, u);
    final from = l.slotStart(1);
    rig.up.sockets.dialError = _errno(101);
    expect((await body(u, from, from + 99)).cut, isTrue);
    expect(rig.w.failureOf(u), isNotNull, reason: 'the cut was recorded');
    rig.up.sockets.dialError = null;
    final again = await body(u, from, from + 99);
    expect(again.cut, isFalse);
    expect(rig.w.startLost(u), isNull);
    // The later body passed the byte of the cut: the old record is gone.
    await until(() => rig.w.failureOf(u) == null, what: 'the record cleared');
  });

  test('a body elsewhere in the file leaves the old record', () async {
    final u = await rig.opened();
    final l = layoutFor(rig, u);
    rig.up.sockets.dialError = _errno(101);
    final from = l.slotStart(1);
    expect((await body(u, from, from + 99)).cut, isTrue);
    rig.up.sockets.dialError = null;
    final later = l.slotStart(3);
    final r = await body(u, later, later + 99);
    expect(r.cut, isFalse);
    expect(rig.w.failureOf(u), isNotNull);
  });

  test('a gap in mid-song, after segments were played, is not lost', () async {
    final u = await rig.opened();
    await segmentZeroLanded(u);
    await play(u, 0, 2);
    rig.up.sockets.dialError = _errno(101);
    final start = clock.now();
    final from = layoutFor(rig, u).slotStart(4);
    final r = await body(u, from, from + 99);
    expect(r.cut, isTrue);
    expect(
      clock.now().difference(start),
      greaterThanOrEqualTo(const Duration(seconds: 39)),
      reason: 'ridden out until the silence deadline',
    );
    await twoBodiesAt(u, 4);
    expect(rig.w.startLost(u), isNull);
  });

  test('repeat one: lost at the change, not in mid-song', () async {
    final u = await rig.opened();
    await play(u, 0, 5);
    // The song starts again from byte 0 with the network gone.
    rig.up.sockets.dialError = _errno(101);
    await twoBodiesFromStart(u, const Duration(seconds: 3));
    expect(rig.w.startLost(u), isNotNull, reason: 'at the change');
    // The network comes back, the song plays on, then a gap in mid-song.
    rig.up.sockets.dialError = null;
    await play(u, 0, 2);
    rig.up.sockets.dialError = _errno(101);
    await twoBodiesAt(u, 4);
    expect(rig.w.startLost(u), isNull, reason: 'in mid-song');
  });

  test(
    'segment 0 from memory, then unreachable: lost at 3.5 s, one body',
    () async {
      final u = await rig.opened();
      await segmentZeroLanded(u);
      final l = layoutFor(rig, u);
      rig.up.sockets.dialError = _errno(101);
      final pump = pumpFor(rig, u, 0, l.slotStart(2) - 1);
      var finished = false;
      drainPump(pump).then((_) => finished = true);
      final start = clock.now();
      bool isWait(String m) => m.startsWith('reconnect ');
      var waits = 0;
      while (true) {
        await until(
          () =>
              rig.w.startLost(u) != null ||
              logs.messages.where(isWait).length > waits,
          what: 'the body to wait or the start to be lost',
        );
        if (rig.w.startLost(u) != null) break;
        clock.advance(rig.w.limits.reconnectWait(++waits));
      }
      expect(clock.now().difference(start), const Duration(milliseconds: 3500));
      expect(finished, isFalse, reason: 'the body is still riding it out');
      pump.stop();
    },
  );
}
