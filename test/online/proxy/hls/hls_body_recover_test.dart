import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_body_pump.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_segment_store.dart';
import 'package:hilody/src/online/data/proxy/plugin_playthrough.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:hilody/src/online/data/proxy/remote_failure_map.dart';
import 'package:hilody/src/online/data/proxy/stream_refresh.dart';
import 'package:hilody/src/online/domain/contract/stream_answer.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../../../playback/support/manual_open_clock.dart';
import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/hls_pump_support.dart';
import 'support/hls_rig.dart';

/// Answers `refresh` at once: the next generation, nothing else.
class _FakeRefresh implements StreamRefresh {
  _FakeRefresh(this._p);

  final Playthrough _p;
  final causes = <RefreshCause>[];
  final deadlines = <DateTime>[];

  @override
  Future<RefreshResult> refresh(
    RefreshCause cause, {
    required DateTime deadline,
  }) async {
    causes.add(cause);
    deadlines.add(deadline);
    _p.answerGen++;
    return Refreshed(_answer, _p.answerGen);
  }
}

final _answer = StreamAnswer(
  url: Uri.parse('https://stream.example.test/media.m3u8'),
  mimeType: 'application/vnd.apple.mpegurl',
  container: StreamContainer.hls,
);

/// One scripted try: a result, or a held answer.
typedef _Step = FutureOr<SegmentRead> Function();

void main() {
  late HlsRig rig;
  late ManualOpenClock clock;
  late Uri u;
  late Playthrough p;
  late _FakeRefresh refresh;
  final logs = RigLogs();

  /// Per slot, the answers of its next tries; a slot with none left (or
  /// without a script) answers its good segment.
  final script = <int, List<_Step>>{};

  /// A slot that always answers the same way once its steps are used.
  final forever = <int, _Step>{};

  /// Every try as `(slot, time)`.
  final tries = <(int, DateTime)>[];
  var perTry = 1;
  var granted = 0;

  SegmentCut cutStatus(int code) => SegmentCut(
    failureOfStatus(
      code,
      installId: rig.w.installId,
      sourceName: 'Test',
      now: clock.now(),
    ),
    gen: p.answerGen,
  );

  /// A store over the scripted fetch: nothing is kept from before.
  void newStore() {
    p.segments = SegmentStore(
      (k, {required cancel, takeRequest}) async {
        tries.add((k, clock.now()));
        for (var i = 0; i < perTry; i++) {
          if (takeRequest != null && !takeRequest()) {
            // As the real fetch answers a refused request.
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
        final steps = script[k];
        final step = steps != null && steps.isNotEmpty
            ? steps.removeAt(0)
            : forever[k] ?? () => SegmentOk(segmentBytes(k, strip: true));
        return step();
      },
      rig.w.limits,
      p.token,
      onFetched: p.noteFetched,
    );
  }

  Future<void> open() async {
    clock = ManualOpenClock();
    rig = await HlsRig.start(limits: hlsManualLimits, clock: clock);
    u = await rig.opened();
    p = rig.w.playthroughs.lookup(rig.w.key(u))!;
    refresh = _FakeRefresh(p);
    p.refresh = refresh;
    newStore();
  }

  setUp(() {
    logs.start();
    script.clear();
    forever.clear();
    tries.clear();
    perTry = 1;
    granted = 0;
  });
  tearDown(() async {
    await rig.close();
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  _Step status(int code) =>
      () => cutStatus(code);

  HlsBodyPump pumpAt(int from, int end) => pumpFor(rig, u, from, end);

  /// Slots [from]..[to] as one body reads them.
  HlsBodyPump slots(int from, int to) {
    final l = layoutFor(rig, u);
    return pumpAt(from == 0 ? 0 : l.slotStart(from), l.slotStart(to + 1) - 1);
  }

  Future<({Uint8List bytes, bool cut})> run(HlsBodyPump pump) =>
      drainStepping(pump, clock, step: const Duration(milliseconds: 100));

  /// The song is open: a body was given segment 0. The segments it fetched
  /// ahead are forgotten, so the test body meets its script.
  Future<void> songOpen() async {
    expect((await run(slots(0, 0))).cut, isFalse);
    expect(p.delivered, isTrue);
    newStore();
    tries.clear();
  }

  List<DateTime> triesOf(int k) => [
    for (final t in tries)
      if (t.$1 == k) t.$2,
  ];

  Duration since(DateTime start, DateTime t) => t.difference(start);

  Matcher near(Duration d) => predicate<Duration>(
    (x) => (x - d).abs() <= const Duration(milliseconds: 150),
    'within 150 ms of $d',
  );

  group('the song is not open yet', () {
    test(
      'segment 0 always 503: two tries, cut, then a body of its own',
      () async {
        await open();
        forever[0] = status(503);
        final start = clock.now();
        final first = await run(slots(0, 0));
        expect(first.cut, isTrue);
        expect(triesOf(0), hasLength(2));
        expect(
          since(start, tries.last.$2),
          near(const Duration(milliseconds: 500)),
        );
        expect(rig.w.failureOf(u)!.code, 'http-503');
        expect(p.dead, isNull);
        // mpv asks again from the start: two tries of its own, then it serves.
        tries.clear();
        forever.remove(0);
        script[0] = [status(503)];
        final second = await run(slots(0, 0));
        expect(second.cut, isFalse);
        expect(triesOf(0), hasLength(2));
        await until(
          () => rig.w.failureOf(u) == null,
          what: 'the record cleared',
        );
      },
    );

    test(
      '503, then 403 and a refresh, then 503: the try after is new',
      () async {
        await open();
        script[0] = [status(503), () => cutStatus(403), () => cutStatus(503)];
        final r = await run(slots(0, 0));
        expect(r.cut, isFalse);
        expect(refresh.causes, [RefreshCause.forbidden]);
        expect(triesOf(0), hasLength(4));
        expect(rig.w.failureOf(u), isNull);
      },
    );

    test(
      'segment 0 from memory, then a gap at segment 1 is ridden out',
      () async {
        await open();
        script[1] = [status(503), status(503), status(503)];
        final r = await run(slots(0, 1));
        expect(r.cut, isFalse);
        expect(triesOf(1), hasLength(4));
        expect(rig.w.failureOf(u), isNull);
      },
    );

    SegmentCut offline() => SegmentCut(
      plainFailure(RemoteFailureKind.offline, rig.w.installId, 'Test'),
      gen: p.answerGen,
    );

    test('a 503 and then offline: the offline one is recorded', () async {
      await open();
      script[0] = [status(503), offline];
      expect((await run(slots(0, 0))).cut, isTrue);
      expect(rig.w.failureOf(u)!.kind, RemoteFailureKind.offline);
      expect(triesOf(0), hasLength(2));
    });

    test('offline and then a 503: the 503 is recorded', () async {
      await open();
      script[0] = [offline, status(503)];
      expect((await run(slots(0, 0))).cut, isTrue);
      expect(rig.w.failureOf(u)!.code, 'http-503');
      expect(triesOf(0), hasLength(2));
    });

    test('a new body from byte 0 of a played song: two tries again', () async {
      await open();
      await songOpen();
      // Slots 1..3 push segment 0 out of the three kept.
      expect((await run(slots(1, 3))).cut, isFalse);
      tries.clear();
      forever[0] = status(503);
      final r = await run(slots(0, 0));
      expect(r.cut, isTrue);
      expect(triesOf(0), hasLength(2));
    });
  });

  group('the song is open', () {
    test(
      'two 503, then served: tries at 0, 0.5 and 1.5 s, nothing recorded',
      () async {
        await open();
        await songOpen();
        script[1] = [status(503), status(503)];
        final start = clock.now();
        final l = layoutFor(rig, u);
        final r = await run(slots(1, 1));
        expect(r.cut, isFalse);
        expect(r.bytes, slotFor(l, 1));
        expect(
          [for (final t in triesOf(1)) since(start, t)],
          [
            near(Duration.zero),
            near(const Duration(milliseconds: 500)),
            near(const Duration(milliseconds: 1500)),
          ],
        );
        expect(rig.w.failureOf(u), isNull);
      },
    );

    test('fails for ever: cut and recorded at 40 s, not dead', () async {
      await open();
      await songOpen();
      forever[1] = status(503);
      final start = clock.now();
      final r = await run(slots(1, 1));
      expect(r.cut, isTrue);
      expect(since(start, clock.now()), near(const Duration(seconds: 40)));
      expect(rig.w.failureOf(u)!.code, 'http-503');
      expect(p.dead, isNull);
    });

    test('a fetch that never answers is cut at 40 s as a timeout', () async {
      await open();
      await songOpen();
      final held = Completer<SegmentRead>();
      forever[1] = () => held.future;
      final start = clock.now();
      final r = await run(slots(1, 1));
      expect(r.cut, isTrue);
      expect(since(start, clock.now()), near(const Duration(seconds: 40)));
      final f = rig.w.failureOf(u)!;
      expect(f.kind, RemoteFailureKind.busy);
      expect(f.code, 'timeout');
      held.complete(cutStatus(503));
    });

    test(
      'the request budget ends it first, with the last transient class',
      () async {
        await open();
        await songOpen();
        perTry = 2;
        granted = 0;
        forever[1] = status(503);
        final begun = clock.now();
        final first = await run(slots(1, 1));
        expect(first.cut, isTrue);
        expect(
          since(begun, clock.now()),
          lessThan(const Duration(seconds: 39)),
          reason: 'the budget, not the silence deadline, ended it',
        );
        expect(granted, rig.w.limits.hlsBodyBudget(1));
        expect(rig.w.failureOf(u)!.code, 'http-503');
        expect(p.dead, isNull);
        // A new body has a new budget.
        final before = granted;
        await run(slots(1, 1));
        expect(granted - before, rig.w.limits.hlsBodyBudget(1));
      },
    );

    test('a 403 of an older generation is tried again at once', () async {
      await open();
      await songOpen();
      final old = cutStatus(403);
      p.answerGen = 2;
      script[1] = [() => old];
      final start = clock.now();
      final r = await run(slots(1, 1));
      expect(r.cut, isFalse);
      expect(refresh.causes, isEmpty);
      expect(
        [for (final t in triesOf(1)) since(start, t)],
        [Duration.zero, Duration.zero],
      );
    });

    test('a bad segment is cut once; another slot is still served', () async {
      await open();
      await songOpen();
      script[1] = [
        () => SegmentCut(
          failureOfRefusal(
            ProxyRefusal.badAnswer,
            installId: rig.w.installId,
            sourceName: 'Test',
          ),
          gen: p.answerGen,
        ),
      ];
      final first = await run(slots(1, 1));
      expect(first.cut, isTrue);
      expect(triesOf(1), hasLength(1));
      expect(rig.w.failureOf(u)!.code, 'bad-answer');
      expect(p.dead, isNull);
      expect((await run(slots(2, 2))).cut, isFalse);
    });

    test('a 403 while the client is paused waits for the resume', () async {
      await open();
      await songOpen();
      final held = Completer<SegmentRead>();
      script[1] = [() => held.future];
      final pump = slots(1, 1);
      var done = false;
      final sub = pump.stream.listen(
        (_) {},
        onError: (Object _) {},
        onDone: () => done = true,
      );
      await until(() => triesOf(1).isNotEmpty, what: 'the demand');
      sub.pause();
      await pumpEventQueue();
      held.complete(cutStatus(403));
      await pumpEventQueue();
      clock.advance(const Duration(seconds: 100));
      await pumpEventQueue();
      expect(
        refresh.causes,
        isEmpty,
        reason: 'nothing is acted on while paused',
      );
      expect(done, isFalse);
      final resumedAt = clock.now();
      sub.resume();
      await until(() => done, what: 'the body to finish');
      expect(refresh.causes, [RefreshCause.forbidden]);
      expect(
        refresh.deadlines.single,
        resumedAt.add(rig.w.limits.demandBudget),
        reason: '40 s are counted from the resume',
      );
      expect(rig.w.failureOf(u), isNull);
    });

    test(
      'a client that pauses while the demand waits: retry, no cut',
      () async {
        await open();
        await songOpen();
        final held = Completer<SegmentRead>();
        script[1] = [() => held.future];
        final l = layoutFor(rig, u);
        final pump = slots(1, 1);
        final got = BytesBuilder(copy: false);
        var done = false;
        final sub = pump.stream.listen(
          got.add,
          onError: (Object _) {},
          onDone: () => done = true,
        );
        await until(() => triesOf(1).isNotEmpty, what: 'the demand');
        sub.pause();
        await pumpEventQueue();
        // The timer armed before the pause passes while the client is away.
        clock.advance(const Duration(seconds: 41));
        await pumpEventQueue();
        expect(done, isFalse);
        expect(rig.w.failureOf(u), isNull);
        sub.resume();
        // The old fetch fails now; the segment is tried again and served.
        held.complete(cutStatus(503));
        var waits = 0;
        while (!done) {
          await pumpEventQueue();
          clock.advance(const Duration(milliseconds: 100));
          if (++waits > 200) break;
        }
        expect(done, isTrue);
        expect(got.takeBytes(), slotFor(l, 1));
        expect(rig.w.failureOf(u), isNull);
        expect(triesOf(1), hasLength(2));
      },
    );
  });
}
