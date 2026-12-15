import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/stream_proxy/attempt.dart';
import 'package:kanaru/src/playback/data/stream_proxy/body_pace.dart';
import 'package:kanaru/src/online/data/proxy/plugin_playthrough.dart';
import 'package:kanaru/src/online/data/proxy/playthroughs.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:kanaru/src/playback/data/stream_proxy/pump_recover.dart';
import 'package:kanaru/src/online/data/proxy/remote_failure_map.dart';
import 'package:kanaru/src/playback/data/stream_proxy/silence_deadline.dart';
import 'package:kanaru/src/online/data/proxy/stream_refresh.dart';
import 'package:kanaru/src/online/domain/contract/stream_answer.dart';
import 'package:kanaru/src/platform/domain/network_cost.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import '../../online/proxy/support/proxy_world.dart';
import '../../online/proxy/support/scripted_network_cost.dart';

class _Pace with BodyPace {
  _Pace(this.hub) {
    startPace();
  }

  @override
  final Playthroughs hub;

  @override
  bool stopped = false;

  @override
  void emit(Uint8List piece) {}
}

/// Answers every refresh with the next generation.
class _Refresh implements StreamRefresh {
  _Refresh(this._p);

  final Playthrough _p;
  var calls = 0;

  @override
  Future<RefreshResult> refresh(
    RefreshCause cause, {
    required DateTime deadline,
  }) async {
    calls++;
    _p.answerGen++;
    return Refreshed(_answer, _p.answerGen);
  }
}

final _answer = StreamAnswer(
  url: Uri.parse('https://stream.example.test/a.mp3'),
  mimeType: 'audio/mpeg',
  container: StreamContainer.mp3,
);

/// What a network event does to the retry loop of one body: it ends a long
/// wait early, and the try it starts is not counted as a failed try of the
/// schedule.
void main() {
  late ProxyWorld w;
  late ScriptedCost cost;
  late Playthrough p;
  late PumpRecover recover;
  late DateTime start;
  late _Pace pace;
  var grants = 0;

  setUp(() async {
    cost = ScriptedCost();
    w = await ProxyWorld.start(cost: cost);
    grants = 0;
    pace = _Pace(w.playthroughs);
    p = Playthrough(
      url: 'u',
      installId: w.installId,
      gen: w.gen,
      itemId: 'i',
      limits: w.limits,
      clock: w.manual,
      onCut: (_, _, _) {},
      onEnded: (_) {},
    )..answerGen = 1;
    recover = PumpRecover(
      hub: w.playthroughs,
      p: p,
      deadline: SilenceDeadline(pace),
      gone: () => pace.stopped,
      cut: (f, {bool record = true}) => pace.stopped = true,
      pos: () => 0,
      onExtra: () => grants++,
    );
    start = w.manual.now();
  });
  tearDown(() => w.close());

  RemoteFailure unreachable() => plainFailure(
    RemoteFailureKind.offline,
    w.installId,
    'S',
    codeUnreachable,
  );

  RemoteFailure http(int status) => failureOfStatus(
    status,
    installId: w.installId,
    sourceName: 'S',
    now: w.manual.now(),
  );

  Duration at() => w.manual.now().difference(start);

  /// Runs the loop over [attempt] for [total], stepping 100 ms; [ups] are
  /// the times a network event comes. [onTry] sees the start time of each
  /// try and returns what it answers.
  Future<List<double>> drive(
    Attempt Function(int index, Duration at) onTry, {
    List<double> ups = const [],
    Duration total = const Duration(seconds: 12),
  }) async {
    final tries = <double>[];
    final upAt = [
      for (final u in ups) Duration(milliseconds: (u * 1000).round()),
    ];
    var next = 0;
    unawaited(
      recover.run(() async {
        tries.add(at().inMilliseconds / 1000);
        return onTry(tries.length - 1, at());
      }),
    );
    while (at() < total) {
      await pumpEventQueue();
      while (next < upAt.length && upAt[next] <= at()) {
        cost.emit(NetworkCostLevel.unmetered);
        next++;
        await pumpEventQueue();
      }
      w.manual.advance(const Duration(milliseconds: 100));
    }
    await pumpEventQueue();
    return tries;
  }

  test(
    'an up at 2 s starts one extra try and keeps the old due time',
    () async {
      final tries = await drive(
        (_, _) => Setback(http(503), gen: 1, transient: true),
        ups: [2],
      );
      expect(tries, [0, 0.5, 1.5, 2, 3.5, 7.5, 11.5]);
      expect(grants, 1);
    },
  );

  test('a failed extra try does not move the start-lost moment', () async {
    // Tries at 0, 0.5, 1.5, an extra one at 3.2 and the scheduled one at
    // 3.5. Its failure is not counted, so the 3 s span is complete only
    // after the try at 3.5 s, as it would be without the event.
    final lost = <bool>[];
    final tries = await drive((i, _) {
      lost.add(p.startLost);
      return Setback(unreachable(), gen: 1, transient: true);
    }, ups: [3.2]);
    expect(tries, [0, 0.5, 1.5, 3.2, 3.5, 7.5, 11.5]);
    // Read at the start of each try: what the tries before it made.
    expect(lost, [false, false, false, false, false, true, true]);
  });

  test(
    'a 403 on an extra try, a refresh: the next failure is a normal try',
    () async {
      final refresh = _Refresh(p);
      p.refresh = refresh;
      final lost = <bool>[];
      final tries = await drive((i, t) {
        lost.add(p.startLost);
        if (i < 3) {
          return Setback(unreachable(), gen: 1, transient: true);
        }
        // The extra try at 2 s: forbidden.
        if (i == 3) return Setback(http(403), gen: p.answerGen);
        // The try after the refresh is a normal one: a plain 503 ends the run
        // of unreachable tries.
        if (i == 4) {
          return Setback(http(503), gen: p.answerGen, transient: true);
        }
        return Setback(unreachable(), gen: p.answerGen, transient: true);
      }, ups: [2]);
      expect(refresh.calls, 1);
      expect(tries.take(6), [0, 0.5, 1.5, 2, 2, 3.5]);
      // At 7.5 s the only unreachable try noted is the one at 3.5 s: no span.
      expect(lost[6], isFalse, reason: 'the extra mark stayed on a normal try');
    },
  );

  test('a successful extra try ends the mark for the next slot', () async {
    // One recover object serves many slots (the HLS body): the extra try
    // worked, so a failure a while later is an ordinary one.
    await drive(
      (i, _) {
        if (i < 3) return Setback(unreachable(), gen: 1, transient: true);
        return const AttemptDone();
      },
      ups: [2],
      total: const Duration(milliseconds: 2500),
    );
    w.manual.advance(const Duration(milliseconds: 1100));
    // The next slot: a plain 503 ends the run of unreachable tries (unless
    // the stale mark skips it), then an unreachable try follows at once, the
    // old due time being past.
    var n = 0;
    unawaited(
      recover.run(() async {
        return n++ == 0
            ? Setback(http(503), gen: 1, transient: true)
            : Setback(unreachable(), gen: 1, transient: true);
      }),
    );
    await pumpEventQueue();
    expect(n, greaterThan(1));
    expect(p.startLost, isFalse, reason: 'the stale mark skipped the 503');
  });

  test('stop ends a sleeping wait and leaves no listener', () async {
    bool? result;
    unawaited(
      recover
          .run(() async => Setback(http(503), gen: 1, transient: true))
          .then((v) => result = v),
    );
    // Through the waits of 0.5 and 1 s into the one of 2 s.
    for (final s in [0.5, 1.0]) {
      await pumpEventQueue();
      expect(w.wake!.listenerCount, 0, reason: 'a short wait listens to none');
      w.manual.advance(Duration(milliseconds: (s * 1000).round()));
    }
    await pumpEventQueue();
    expect(w.wake!.listenerCount, 1);
    final timers = w.manual.pendingTimers;
    pace.stopped = true;
    recover.stop();
    await pumpEventQueue();
    expect(result, isFalse);
    expect(w.wake!.listenerCount, 0);
    expect(w.manual.pendingTimers, timers - 1, reason: 'the wait timer');
  });
}
