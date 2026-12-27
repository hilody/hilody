import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/hls/flat_layout.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_body_pump.dart';

import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/hls_pump_support.dart';
import 'support/hls_rig.dart';

void main() {
  late HlsRig rig;
  final logs = RigLogs();
  setUp(logs.start);
  tearDown(() async {
    await rig.close();
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  Future<Uri> open({int segments = 4}) async {
    rig = await HlsRig.start(segments: segments);
    return rig.opened();
  }

  HlsBodyPump pumpOf(Uri u, int from, int end) => pumpFor(rig, u, from, end);
  FlatLayout layoutOf(Uri u) => layoutFor(rig, u);
  final drain = drainPump;
  final slotOf = slotFor;

  test('the header range is the layout header and needs no segment', () async {
    final u = await open();
    final l = layoutOf(u);
    final r = await drain(pumpOf(u, 0, l.initLength - 1));
    expect(r.cut, isFalse);
    expect(r.bytes, l.header);
    expect(rig.up.hits('/seg/0.m4s'), 0);
  });

  test('a third GET leaves the segment fetch of the others whole', () async {
    final u = await open(segments: 3);
    final l = layoutOf(u);
    final held = rig.up.holds['/seg/1.m4s'] = Completer<void>();
    final one = rig.get(u);
    await until(() => rig.handler.openBodies == 1);
    final two = rig.get(u);
    await until(() => rig.handler.openBodies == 2);
    final three = rig.get(u);
    expect((await one).cut, isTrue);
    expect(rig.handler.openBodies, 2);
    held.complete();
    final second = await two;
    final third = await three;
    expect(second.cut, isFalse);
    expect(third.cut, isFalse);
    expect(second.body.length, l.total);
    expect(second.body.sublist(l.slotStart(1), l.slotStart(2)), slotOf(l, 1));
    expect(third.body, second.body);
    expect(rig.w.failureOf(u), isNull);
  });

  test('a whole slot is segment, free header and zeros', () async {
    final u = await open();
    final l = layoutOf(u);
    final r = await drain(pumpOf(u, l.slotStart(2), l.slotStart(3) - 1));
    expect(r.cut, isFalse);
    expect(r.bytes.length, l.slotSizeOf(2));
    expect(r.bytes, slotOf(l, 2));
  });

  test('the whole body up to total - 1 is served', () async {
    final u = await open(segments: 3);
    final l = layoutOf(u);
    final r = await drain(pumpOf(u, 0, l.total - 1));
    expect(r.cut, isFalse);
    expect(r.bytes.length, l.total);
    expect(r.bytes.sublist(0, l.initLength), l.header);
    expect(r.bytes.sublist(l.slotStart(2)), slotOf(l, 2));
  });

  test(
    'a range starting mid-slot, in the segment and in the padding',
    () async {
      final u = await open();
      final l = layoutOf(u);
      final slot = slotOf(l, 1);
      final s = l.slotStart(1);
      final len = segmentBytes(1, strip: true).length;
      for (final (a, b) in [
        (10, 200),
        (len - 4, len + 20),
        (len + 50, len + 9000),
      ]) {
        final r = await drain(pumpOf(u, s + a, s + b - 1));
        expect(r.cut, isFalse, reason: 'range $a-$b');
        expect(r.bytes, slot.sublist(a, b), reason: 'range $a-$b');
      }
    },
  );

  test('a range ending mid-padding stops there', () async {
    final u = await open();
    final l = layoutOf(u);
    final end = l.slotStart(0) + 5000;
    final r = await drain(pumpOf(u, l.slotStart(0), end));
    expect(r.bytes.length, 5001);
    expect(r.bytes, slotOf(l, 0).sublist(0, 5001));
  });

  test('the padding of slot k never waits for segment k + 1', () async {
    final u = await open();
    final l = layoutOf(u);
    final hold = rig.up.holds['/seg/1.m4s'] = Completer<void>();
    expect(rig.up.hits('/seg/1.m4s'), 0);
    final pump = pumpOf(u, l.slotStart(0), l.slotStart(1) + 10);
    var got = 0;
    final done = Completer<void>();
    pump.stream.listen(
      (c) => got += c.length,
      onError: (Object _) {},
      onDone: done.complete,
    );
    await until(() => got >= l.slotSizeOf(0), what: 'slot 0 sent');
    expect(got, l.slotSizeOf(0), reason: 'slot 0 complete while 1 is held');
    expect(done.isCompleted, isFalse);
    await until(
      () => rig.up.hits('/seg/1.m4s') > 0,
      what: 'slot 1 prefetched upstream',
    );
    expect(rig.up.hits('/seg/1.m4s'), 1, reason: 'k + 1 is prefetched');
    hold.complete();
    await done.future.timeout(const Duration(seconds: 5));
    expect(got, l.slotSizeOf(0) + 11);
  });

  test('30 far seeks over a 371-slot layout are never cut', () async {
    final u = await open(segments: 371);
    final l = layoutOf(u);
    expect(l.segmentCount, 371);
    for (var i = 0; i < 30; i++) {
      final k = (i * 97 + 13) % 371;
      final r = await drain(pumpOf(u, l.slotStart(k), l.slotStart(k) + 99));
      expect(r.cut, isFalse, reason: 'seek $i to slot $k');
      expect(r.bytes.length, 100);
    }
    expect(rig.w.cuts, isEmpty);
    expect(rig.w.failureOf(u), isNull);
  });

  test(
    'the last slot makes no request past the playlist and no warning',
    () async {
      final u = await open(segments: 3);
      final l = layoutOf(u);
      final r = await drain(pumpOf(u, l.slotStart(2), l.total - 1));
      expect(r.cut, isFalse);
      // reuse-ok: test-real-sleep: negative-wait: a request past the playlist end would need time to be sent; nothing positive to wait for
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(rig.up.hits('/seg/3.m4s'), 0);
      expect(
        logs.records.where((r) => r.level.value >= 900).map((r) => r.message),
        isEmpty,
      );
    },
  );
}
