import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_body_pump.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_segment_store.dart';
import 'package:kanaru/src/online/data/proxy/playthrough.dart';
import 'package:kanaru/src/online/data/proxy/proxy_refusal.dart';
import 'package:kanaru/src/online/data/proxy/remote_failure_map.dart';
import 'package:kanaru/src/platform/domain/network_cost.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import '../../../playback/support/manual_open_clock.dart';
import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import '../support/scripted_network_cost.dart';
import 'support/hls_pump_support.dart';
import 'support/hls_rig.dart';

typedef _Step = FutureOr<SegmentRead> Function();

/// A network event while an HLS body waits to reconnect: the same wake rule
/// as the progressive body, on the scripted segment store.
void main() {
  late HlsRig rig;
  late ManualOpenClock clock;
  late ScriptedCost cost;
  late Uri u;
  late Playthrough p;
  final logs = RigLogs();

  final forever = <int, _Step>{};
  final tries = <(int, double)>[];
  late DateTime t0;
  var perTry = 1;
  var granted = 0;

  double now() => clock.now().difference(t0).inMilliseconds / 1000;

  SegmentCut cutStatus(int code) => SegmentCut(
    failureOfStatus(
      code,
      installId: rig.w.installId,
      sourceName: 'Test',
      now: clock.now(),
    ),
    gen: p.answerGen,
  );

  SegmentCut unreachable() => SegmentCut(
    plainFailure(
      RemoteFailureKind.offline,
      rig.w.installId,
      'Test',
      codeUnreachable,
    ),
    gen: p.answerGen,
  );

  /// A store over the scripted fetch: it counts the requests it is allowed.
  void newStore() {
    p.segments = SegmentStore(
      (k, {required cancel, takeRequest}) async {
        tries.add((k, now()));
        for (var i = 0; i < perTry; i++) {
          if (takeRequest != null && !takeRequest()) {
            return SegmentCut(
              failureOfRefusal(
                ProxyRefusal.badAnswer,
                installId: rig.w.installId,
                sourceName: 'Test',
              ),
              gen: p.answerGen,
            );
          }
          granted++;
        }
        final step = forever[k];
        return step != null ? step() : SegmentOk(segmentBytes(k, strip: true));
      },
      rig.w.limits,
      p.token,
      onFetched: p.noteFetched,
    );
  }

  setUp(() async {
    logs.start();
    forever.clear();
    tries.clear();
    perTry = 1;
    granted = 0;
    clock = ManualOpenClock();
    cost = ScriptedCost();
    rig = await HlsRig.start(limits: hlsManualLimits, clock: clock, cost: cost);
    u = await rig.opened();
    p = rig.w.playthroughs.lookup(rig.w.key(u))!;
    // The open's own prefetch of segment 0 is the only fetch in flight: let
    // it land, so it cannot mark the stream fed later.
    await until(() => p.segments!.has(0), what: 'segment 0 to land');
    newStore();
    t0 = clock.now();
  });
  tearDown(() async {
    await rig.close();
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  HlsBodyPump slot(int k) {
    final l = layoutFor(rig, u);
    return pumpFor(rig, u, k == 0 ? 0 : l.slotStart(k), l.slotStart(k + 1) - 1);
  }

  /// The song is open: a body was given segment 0; the clock restarts.
  Future<void> songOpen() async {
    final done = Completer<bool>();
    unawaited(drainPump(slot(0)).then((r) => done.complete(r.cut)));
    expect(await done.future, isFalse);
    expect(p.delivered, isTrue);
    newStore();
    tries.clear();
    granted = 0;
    t0 = clock.now();
  }

  /// Steps [clock] by 100 ms until every pump in [pumps] ended; [ups] are
  /// the times an event comes. Returns what each pump read.
  Future<List<({Uint8List bytes, bool cut})>> run(
    List<HlsBodyPump> pumps, {
    List<double> ups = const [],
    FutureOr<void> Function(double at)? atStep,
  }) async {
    final results = List<({Uint8List bytes, bool cut})?>.filled(
      pumps.length,
      null,
    );
    for (var i = 0; i < pumps.length; i++) {
      drainPump(pumps[i]).then((r) => results[i] = r);
    }
    var next = 0;
    for (var i = 0; i < 1000 && results.any((r) => r == null); i++) {
      await pumpEventQueue();
      while (next < ups.length && ups[next] <= now()) {
        cost.emit(NetworkCostLevel.unmetered);
        next++;
        await pumpEventQueue();
      }
      await atStep?.call(now());
      clock.advance(const Duration(milliseconds: 100));
    }
    await pumpEventQueue();
    return [for (final r in results) r!];
  }

  List<double> triesOf(int k) => [
    for (final t in tries)
      if (t.$1 == k) t.$2,
  ];

  test(
    'not open yet: two tries and a cut at 0.5 s, whatever the events',
    () async {
      forever[0] = () => cutStatus(503);
      final r = await run([slot(0)], ups: [0.1, 0.2, 0.3, 0.4]);
      expect(r.single.cut, isTrue);
      expect(triesOf(0), [0, 0.5]);
      expect(rig.w.failureOf(u)!.code, 'http-503');
    },
  );

  test('song open, a dead network, ups at 2, 12 and 20 s', () async {
    await songOpen();
    forever[1] = () => cutStatus(503);
    final r = await run([slot(1)], ups: [2, 12, 20]);
    expect(r.single.cut, isTrue);
    expect(triesOf(1), [
      0, 0.5, 1.5, 2, 3.5, 7.5, 11.5, 12, 15.5, 19.5, 20, 23.5, //
      27.5, 31.5, 35.5, 39.5,
    ]);
    expect(
      now(),
      inInclusiveRange(40, 40.1),
      reason: 'the silence deadline, not the budget',
    );
    expect(granted, 16);
  });

  test('a try that costs 2 requests: every extra try is paid for', () async {
    await songOpen();
    perTry = 2;
    forever[1] = () => cutStatus(503);
    final r = await run([slot(1)], ups: [2, 12, 20]);
    expect(r.single.cut, isTrue);
    // 20 requests of the budget and 4 per extra try: 16 tries of 2.
    expect(granted, rig.w.limits.hlsBodyBudget(1) + 3 * 4);
    expect(triesOf(1), hasLength(16));
    expect(now(), inInclusiveRange(40, 40.1));
  });

  test('two bodies on one slot, one event: one fetch', () async {
    await songOpen();
    final held = Completer<SegmentRead>();
    forever[1] = () => cutStatus(503);
    final seen = <int>[];
    final results = await run(
      [slot(1), slot(1)],
      ups: [2],
      atStep: (at) async {
        seen.add(triesOf(1).length);
        if (at >= 1.9 && at < 1.95) {
          // Before the event at 2 s: the fetch both woken bodies ask for
          // stays in flight until the test lets it end.
          forever[1] = () => held.future;
        }
        if (at >= 2.1 && !held.isCompleted) {
          expect(
            triesOf(1).where((t) => t == 2),
            hasLength(1),
            reason: 'one request for two woken bodies',
          );
          held.complete(SegmentOk(segmentBytes(1, strip: true)));
        }
      },
    );
    expect(results.map((r) => r.cut), [false, false]);
  });

  test('start lost: 3.5 s, not the extra try at 3.2 s', () async {
    // The song is open but nothing came from upstream yet (a fetched
    // segment would end the question).
    p.delivered = true;
    newStore();
    t0 = clock.now();
    forever[1] = unreachable;
    final lost = <(double, bool)>[];
    var seen = 0;
    await run(
      [slot(1)],
      ups: [3.2],
      atStep: (at) {
        if (tries.length > seen) {
          seen = tries.length;
          lost.add((tries.last.$2, p.startLost));
        }
      },
    );
    expect(triesOf(1).take(5), [0, 0.5, 1.5, 3.2, 3.5]);
    expect(lost.take(5), [
      (0, false),
      (0.5, false),
      (1.5, false),
      (3.2, false),
      (3.5, true),
    ]);
  });
}
