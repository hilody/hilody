import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/proxy_limits.dart';

import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/hls_pump_support.dart';
import 'support/hls_rig.dart';

const _limits = ProxyLimits(
  gateReuse: Duration.zero,
  stall: Duration(seconds: 2),
  demandBudget: Duration(seconds: 5),
  chunkHeadDeadline: Duration(seconds: 5),
  startLostAfter: Duration(milliseconds: 400),
);

SocketException _errno(int code) =>
    SocketException('x', osError: OSError('x', code));

/// HLS: a segment that cannot be fetched cuts the body (after one retry) and
/// records; mpv asks again from the same byte. The times belong to the
/// playthrough, so the second ask does not start the count over.
void main() {
  late HlsRig rig;
  final logs = RigLogs();
  setUp(() async {
    logs.start();
    rig = await HlsRig.start(segments: 4, limits: _limits);
  });
  tearDown(() async {
    await rig.close();
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  test('bodies cut by a gap without end: lost after the time', () async {
    final u = await rig.opened();
    final l = layoutFor(rig, u);
    rig.up.sockets.dialError = _errno(101);
    final from = l.slotStart(1);
    final first = await drainPump(pumpFor(rig, u, from, from + 99));
    expect(first.cut, isTrue);
    expect(rig.w.startLost(u), isNull, reason: 'one try is not yet 0.4 s');
    final second = await drainPump(pumpFor(rig, u, from, from + 99));
    expect(second.cut, isTrue);
    expect(rig.w.startLost(u), isNotNull);
  });

  test('a gap that ends: served, no record, never lost', () async {
    final u = await rig.opened();
    final l = layoutFor(rig, u);
    final from = l.slotStart(1);
    rig.up.sockets.dialError = _errno(101);
    expect((await drainPump(pumpFor(rig, u, from, from + 99))).cut, isTrue);
    expect(rig.w.failureOf(u), isNotNull, reason: 'the cut was recorded');
    rig.up.sockets.dialError = null;
    final again = await drainPump(pumpFor(rig, u, from, from + 99));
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
    expect((await drainPump(pumpFor(rig, u, from, from + 99))).cut, isTrue);
    rig.up.sockets.dialError = null;
    final later = l.slotStart(3);
    final r = await drainPump(pumpFor(rig, u, later, later + 99));
    expect(r.cut, isFalse);
    expect(rig.w.failureOf(u), isNotNull);
  });
}
