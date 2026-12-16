import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/hls/flat_layout.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_body_pump.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_segment_store.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/fmp4_builder.dart';
import 'support/hls_fixtures.dart';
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

  test('a body spends only its own request budget', () async {
    final u = await open();
    final p = rig.w.playthroughs.lookup(rig.w.key(u))!;
    final l = layoutOf(u);
    var granted = 0;
    // One slot of span: 4 x 1 + 16 requests, then the fetch is refused.
    p.segments = SegmentStore(
      (k, {required cancel, takeRequest}) async {
        while (takeRequest!()) {
          granted++;
        }
        return SegmentCut(
          failureOfRefusal(
            ProxyRefusal.badAnswer,
            installId: rig.w.installId,
            sourceName: 'Test',
          ),
          gen: 1,
        );
      },
      rig.w.limits,
      p.token,
    );
    final r = await drain(pumpOf(u, l.slotStart(1), l.slotStart(1) + 99));
    expect(r.cut, isTrue);
    expect(granted, rig.w.limits.hlsBodyBudget(1));
    expect(rig.w.failureOf(u)!.code, 'bad-answer');
    // A new body gets a new budget.
    final before = granted;
    await drain(pumpOf(u, l.slotStart(2), l.slotStart(2) + 99));
    expect(granted - before, rig.w.limits.hlsBodyBudget(1));
  });

  group('a crafted slot cuts the body at the slot start', () {
    final crafted = <String, Uint8List Function()>{
      'playlist text': () =>
          Uint8List.fromList(utf8.encode(mediaText(segments: 2))),
      'a polyglot free box': () => buildSegment(
        tfdt: segmentTicks,
        extra: [box('free', List.filled(16, 0))],
      ),
      'a base-data-offset': () =>
          buildSegment(tfdt: segmentTicks, tfhdFlags: 0x020001),
    };
    for (final entry in crafted.entries) {
      test(entry.key, () async {
        final u = await open();
        final l = layoutOf(u);
        rig.up.put('/seg/1.m4s', entry.value());
        final r = await drain(pumpOf(u, l.slotStart(0), l.slotStart(2) - 1));
        expect(r.cut, isTrue);
        expect(r.bytes.length, l.slotSizeOf(0), reason: 'cut at slot 1 start');
        final f = rig.w.failureOf(u)!;
        expect(f.code, 'bad-answer');
        expect(f.kind, RemoteFailureKind.track);
        expect(rig.w.cuts, hasLength(1));
      });
    }
  });

  test('a lock between slots cuts with proLocked', () async {
    final u = await open();
    final l = layoutOf(u);
    final pump = pumpOf(u, l.slotStart(0), l.total - 1);
    var got = 0;
    final done = Completer<void>();
    pump.stream.listen(
      (c) {
        got += c.length;
        if (got >= l.slotSizeOf(0)) rig.w.locked = {rig.w.installId};
      },
      onError: (Object _) {},
      onDone: done.complete,
    );
    await done.future.timeout(const Duration(seconds: 5));
    expect(rig.w.failureOf(u)!.kind, RemoteFailureKind.proLocked);
  });

  test('a paused client holds the zeros', () async {
    final u = await open();
    final l = layoutOf(u);
    final pump = pumpOf(u, l.slotStart(0), l.slotStart(1) - 1);
    var got = 0;
    late final StreamSubscription<List<int>> sub;
    var paused = false;
    sub = pump.stream.listen((c) {
      got += c.length;
      if (!paused) {
        paused = true;
        sub.pause();
      }
    });
    await until(() => paused, what: 'the first chunk, then the pause');
    final at = got;
    // reuse-ok: test-real-sleep: negative-wait: bytes while paused would need time to arrive; nothing positive to wait for
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(got, at, reason: 'bytes arrived while paused');
    expect(at, lessThan(l.slotSizeOf(0)));
    final done = Completer<void>();
    sub.onDone(done.complete);
    sub.resume();
    await done.future.timeout(const Duration(seconds: 5));
    expect(got, l.slotSizeOf(0));
  });

  test('a client that leaves mid-body records nothing', () async {
    final u = await open();
    final l = layoutOf(u);
    final hold = rig.up.holds['/seg/1.m4s'] = Completer<void>();
    expect(rig.up.hits('/seg/1.m4s'), 0);
    final pump = pumpOf(u, l.slotStart(0), l.total - 1);
    var got = 0;
    final sub = pump.stream.listen((c) => got += c.length);
    // Slot 0 is out and slot 1 is being demanded.
    await until(() => got >= l.slotSizeOf(0), what: 'slot 0 sent');
    await until(
      () => rig.up.hits('/seg/1.m4s') > 0,
      what: 'slot 1 demanded upstream',
    );
    expect(got, lessThan(l.total - l.initLength));
    await sub.cancel();
    final store = rig.w.playthroughs.lookup(rig.w.key(u))!.segments!;
    expect(store.inFlight, greaterThan(0), reason: 'the held fetch is running');
    hold.complete();
    await until(() => store.inFlight == 0, what: 'the held fetch finished');
    // reuse-ok: test-real-sleep: negative-wait: a failure or cut recorded after the client left would need time to appear
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(rig.w.failureOf(u), isNull);
    expect(rig.w.cuts, isEmpty);
  });
}
