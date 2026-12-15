import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' show pumpEventQueue;
import 'package:kanaru/src/playback/data/stream_proxy/body_stream.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_layout.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_body_pump.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';

import '../../../../playback/support/manual_open_clock.dart';
import '../../../../support/async_settle.dart';
import '../../support/rig_checks.dart';
import 'hls_rig.dart';

/// A pump for [from]..[end] of the playthrough opened for [u].
HlsBodyPump pumpFor(HlsRig rig, Uri u, int from, int end) => HlsBodyPump(
  rig.w.playthroughs,
  rig.w.playthroughs.lookup(rig.w.key(u))!,
  from: from,
  end: end,
);

FlatLayout layoutFor(HlsRig rig, Uri u) =>
    rig.w.playthroughs.lookup(rig.w.key(u))!.hls!.layout;

/// Reads [pump] to its end; `cut` is true when it ended short.
Future<({Uint8List bytes, bool cut})> drainPump(HlsBodyPump pump) async {
  final got = BytesBuilder(copy: false);
  var cut = false;
  try {
    await for (final c in pump.stream) {
      got.add(c);
    }
  } on BodyCut {
    cut = true;
  }
  return (bytes: got.takeBytes(), cut: cut);
}

/// Slot [k] as it must read: segment, `free` header, zeros.
Uint8List slotFor(FlatLayout l, int k) {
  final seg = segmentBytes(k, strip: true);
  final out = Uint8List(l.slotSizeOf(k))..setAll(0, seg);
  out.setAll(seg.length, l.freeHeader(k, seg.length));
  return out;
}

/// Reads [pump] to its end while a manual [clock] moves by [step] each time
/// the event queue is quiet. For bodies whose fetches are scripted (no socket
/// work): every wait they arm is a timer of the clock.
Future<({Uint8List bytes, bool cut})> drainStepping(
  HlsBodyPump pump,
  ManualOpenClock clock, {
  Duration step = const Duration(milliseconds: 250),
  int max = 1000,
}) async {
  ({Uint8List bytes, bool cut})? result;
  drainPump(pump).then((r) => result = r);
  for (var i = 0; i < max && result == null; i++) {
    await pumpEventQueue();
    clock.advance(step);
  }
  await pumpEventQueue();
  return result!;
}

/// Reads [pump] to its end on a manual [clock] with real socket work: each
/// time the body (or a reload) logs that it armed a backoff wait, the clock
/// moves by exactly that wait. The timer is armed in the same turn as the
/// line, so no advance can overtake the socket work before it.
Future<({Uint8List bytes, bool cut})> drainOnWaits(
  HlsBodyPump pump,
  ManualOpenClock clock,
  RigLogs logs,
  ProxyLimits limits,
) async {
  ({Uint8List bytes, bool cut})? result;
  drainPump(pump).then((r) => result = r);
  bool isWait(String m) =>
      m.startsWith('reconnect ') || m.startsWith('hls reload retry ');
  var seen = logs.messages.where(isWait).length;
  while (result == null) {
    await until(
      () => result != null || logs.messages.where(isWait).length > seen,
      what: 'the body to finish or wait',
    );
    if (result != null) break;
    final line = logs.messages.where(isWait).elementAt(seen++);
    final n = int.parse(RegExp(r'(\d+)').firstMatch(line)!.group(1)!);
    clock.advance(limits.reconnectWait(n));
  }
  return result!;
}
