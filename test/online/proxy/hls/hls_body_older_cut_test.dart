import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/hls_pump_support.dart';
import 'support/hls_rig.dart';

/// A cut record is cleared by an older body only after upstream answered a
/// request that body began after the cut: a segment read ahead before the cut
/// proves nothing.
void main() {
  late HlsRig rig;
  final logs = RigLogs();
  setUp(logs.start);
  tearDown(() async {
    await rig.close();
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  /// An older body from slot 0, held after its first piece with segment 1
  /// read ahead; then a cut inside slot 1 recorded by a newer body. Segment 2
  /// is fetched after the cut: held ([recovered] false, upstream silent) or
  /// answered.
  Future<({Uri u, int Function() got, StreamSubscription<List<int>> sub})>
  olderAfterCut({required bool recovered}) async {
    rig = await HlsRig.start(segments: 4);
    final u = await rig.opened();
    final l = layoutFor(rig, u);
    final p = rig.w.playthroughs.lookup(rig.w.key(u))!;
    var older = 0;
    final gotFirst = Completer<void>();
    late final StreamSubscription<List<int>> sub;
    sub = pumpFor(rig, u, l.slotStart(0), l.total - 1).stream.listen((c) {
      older += c.length;
      if (!gotFirst.isCompleted) {
        sub.pause();
        gotFirst.complete();
      }
    }, onError: (Object _) {});
    await gotFirst.future;
    await until(() => p.segments!.has(1), what: 'segment 1 read ahead');
    if (!recovered) rig.up.holds['/seg/2.m4s'] = Completer<void>();
    // What a newer body's cut leaves behind.
    p.cuts++;
    p.cutAt = l.slotStart(1) + 100;
    rig.w.memory.record(
      p.url,
      RemoteFailure(
        RemoteFailureKind.busy,
        installId: rig.w.installId,
        sourceName: 'Test',
        code: 'stall',
      ),
      seq: p.seq,
    );
    sub.resume();
    return (u: u, got: () => older, sub: sub);
  }

  test(
    'offline: a segment read ahead before the cut does not clear it',
    () async {
      final r = await olderAfterCut(recovered: false);
      final l = layoutFor(rig, r.u);
      await until(
        () => r.got() > l.slotSizeOf(0) + 300,
        what: 'the older body past the cut point',
      );
      expect(rig.w.failureOf(r.u), isNotNull);
      await r.sub.cancel();
    },
  );

  test('recovered: a segment fetched after the cut clears it', () async {
    final r = await olderAfterCut(recovered: true);
    final l = layoutFor(rig, r.u);
    await until(
      () => r.got() > l.slotSizeOf(0) + l.slotSizeOf(1) + 100,
      what: 'the older body into slot 2',
    );
    await r.sub.cancel();
    expect(rig.w.failureOf(r.u), isNull);
  });
}
