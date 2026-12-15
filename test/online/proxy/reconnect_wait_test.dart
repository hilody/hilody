import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/stream_proxy/network_wake.dart';
import 'package:kanaru/src/playback/data/stream_proxy/reconnect_wait.dart';

import '../../playback/support/manual_open_clock.dart';
import 'support/scripted_network_cost.dart';
import 'support/wait_run.dart';

void main() {
  test('no event: today\'s schedule 0.5, 1, 2, 4, 4 s', () async {
    final r = WaitRun();
    await r.run();
    expect(r.times, [0, 0.5, 1.5, 3.5, 7.5, 11.5]);
    expect(r.extras, 0);
  });

  test('no source at all: the same schedule', () async {
    final r = WaitRun(withWake: false, ups: [2]);
    await r.run();
    expect(r.times, [0, 0.5, 1.5, 3.5, 7.5, 11.5]);
  });

  test('one up at 2 s: one extra try, the old due time stays', () async {
    final r = WaitRun(ups: [2]);
    await r.run();
    expect(r.times, [0, 0.5, 1.5, 2, 3.5, 7.5, 11.5]);
    expect(r.extras, 1);
  });

  test('an up in a wait of 0.5 or 1 s moves nothing', () async {
    final r = WaitRun(ups: [0.2, 1.0]);
    await r.run();
    expect(r.times, [0, 0.5, 1.5, 3.5, 7.5, 11.5]);
    expect(r.extras, 0);
  });

  test('an up that came in a short wait buys no later try', () async {
    // The up at 0.2 is spent by the end of that wait: the long wait at
    // 1.5 s sleeps its full time.
    final r = WaitRun(ups: [0.2]);
    await r.run();
    expect(r.times, [0, 0.5, 1.5, 3.5, 7.5, 11.5]);
  });

  test('an up during a failing try skips the next long wait', () async {
    // The third try (at 1.5 s) lasts 0.4 s; the up comes at 1.7 s.
    final r = WaitRun(
      ups: [1.7],
      tryTakes: (i) => i == 2 ? secs(0.4) : Duration.zero,
    );
    await r.run();
    expect(r.times, [0, 0.5, 1.5, 1.9, 3.9, 7.9, 11.9]);
    expect(r.extras, 1);
  });

  test('an up while no listener exists is counted, not lost', () async {
    // The event lands between two waits (a try is running, or the loop has
    // not reached the wait yet): only the counter can know it.
    final clock = ManualOpenClock();
    final cost = ScriptedCost(sync: true);
    final wake = NetworkWake(cost);
    addTearDown(wake.close);
    final w = ReconnectWait(limits: waitLimits, clock: clock, wake: wake);
    for (final s in [0.5, 1.0]) {
      final f = w.wait(const Duration(minutes: 1));
      clock.advance(secs(s));
      expect(await f, isFalse);
    }
    cost.emit(waitUp);
    expect(await w.wait(const Duration(minutes: 1)), isTrue);
    expect(clock.pendingTimers, 0, reason: 'the wait was skipped');
    // The old due time stays: the next wait is the rest of the 2 s step.
    var ended = false;
    final next = w.wait(const Duration(minutes: 1)).then((_) => ended = true);
    clock.advance(secs(1.9));
    await pumpEventQueue();
    expect(ended, isFalse);
    clock.advance(secs(0.1));
    await next;
    expect(ended, isTrue);
  });

  test('a false up at 5 s does not spend the one at 14.2 s', () async {
    final r = WaitRun(
      ups: [5, 14.2],
      linkAt: secs(14.2),
      limit: const Duration(seconds: 40),
    );
    await r.run();
    expect(r.times, [0, 0.5, 1.5, 3.5, 5, 7.5, 11.5, 14.2]);
  });

  test('a flap every 100 ms: 3 extra tries, then today\'s schedule', () async {
    final r = WaitRun(
      ups: [for (var i = 1; i < 400; i++) i / 10],
      limit: const Duration(seconds: 40),
    );
    await r.run();
    expect(r.times, [
      0, 0.5, 1.5, 1.5, 1.6, 1.7, 3.5, //
      7.5, 11.5, 15.5, 19.5, 23.5, 27.5, 31.5, 35.5, 39.5,
    ]);
    expect(r.times.length, 16);
    expect(r.extras, 3);
  });

  test('reset after progress gives 3 extra tries again', () async {
    final clock = ManualOpenClock();
    final cost = ScriptedCost();
    final wake = NetworkWake(cost);
    addTearDown(wake.close);
    final w = ReconnectWait(limits: waitLimits, clock: clock, wake: wake);
    Future<bool> longWaitWithUp() async {
      final f = w.wait(const Duration(minutes: 1));
      await pumpEventQueue();
      cost.emit(waitUp);
      await pumpEventQueue();
      // A wake has returned by now; otherwise the wait runs out its time.
      var over = false;
      unawaited(f.then((_) => over = true));
      await pumpEventQueue();
      if (!over) clock.advance(const Duration(seconds: 5));
      return f;
    }

    for (final s in [0.5, 1.0]) {
      final f = w.wait(const Duration(minutes: 1));
      clock.advance(secs(s));
      await f;
    }
    // The third wait is 2 s: three ups buy three tries, the fourth is cap.
    expect(
      [for (var i = 0; i < 3; i++) await longWaitWithUp()],
      [true, true, true],
    );
    expect(await longWaitWithUp(), isFalse, reason: 'the cap of 3');
    w.reset();
    for (final s in [0.5, 1.0]) {
      final f = w.wait(const Duration(minutes: 1));
      clock.advance(secs(s));
      await f;
    }
    expect(await longWaitWithUp(), isTrue, reason: 'a new incident');
  });

  group('stop', () {
    test('in the turn of an up: one completion, nothing left', () async {
      final r = WaitRun(syncUps: true, limit: const Duration(minutes: 5));
      final woke = <bool>[];
      // Reach the wait of 2 s (the third).
      unawaited(r.wait.wait(const Duration(minutes: 5)).then(woke.add));
      await pumpEventQueue();
      expect(r.clock.pendingTimers, 1);
      // Both in one turn: the up first, then the stop.
      r.cost.emit(waitUp);
      r.wait.stop();
      await pumpEventQueue();
      expect(woke, [false], reason: 'a stopped wait is not a wake');
      expect(r.extras, 0);
      expect(r.clock.pendingTimers, 0);
      expect(r.wake!.listenerCount, 0);
    });

    test('while asleep: no timer and no listener', () async {
      final r = WaitRun();
      r.wait.next();
      final f = r.wait.wait(const Duration(minutes: 5));
      await pumpEventQueue();
      r.wait.stop();
      expect(await f, isFalse);
      expect(r.clock.pendingTimers, 0);
      expect(r.wake!.listenerCount, 0);
    });
  });

  test('a normal end leaves no timer and no listener', () async {
    final r = WaitRun();
    await r.run();
    expect(r.clock.pendingTimers, 0);
    expect(r.wake!.listenerCount, 0);
  });

  test('a wait cut short by the time left is not woken', () async {
    // Planned 0.5, 1, 2 s, then 4 s but only 0.8 s left.
    final r = WaitRun(ups: [3.9], limit: secs(4.3));
    await r.run();
    expect(r.times, [0, 0.5, 1.5, 3.5]);
    expect(r.extras, 0);
  });

  test('a clock that steps back does not stretch the next wait', () async {
    final clock = ManualOpenClock();
    final cost = ScriptedCost(sync: true);
    final wake = NetworkWake(cost);
    addTearDown(wake.close);
    final w = ReconnectWait(limits: waitLimits, clock: clock, wake: wake);
    for (final s in [0.5, 1.0]) {
      final f = w.wait(const Duration(minutes: 1));
      clock.advance(secs(s));
      await f;
    }
    final woken = w.wait(const Duration(minutes: 1));
    await pumpEventQueue();
    cost.emit(waitUp);
    expect(await woken, isTrue);
    // The system clock is corrected 30 s back while the extra try runs.
    clock.advance(-const Duration(seconds: 30));
    var ended = false;
    final next = w.wait(const Duration(minutes: 5)).then((_) => ended = true);
    clock.advance(secs(2));
    await next;
    expect(ended, isTrue, reason: 'at most the 2 s step, not 32 s');
  });

  test('reset clears the old due time', () async {
    final clock = ManualOpenClock();
    final cost = ScriptedCost(sync: true);
    final wake = NetworkWake(cost);
    addTearDown(wake.close);
    final w = ReconnectWait(limits: waitLimits, clock: clock, wake: wake);
    for (final s in [0.5, 1.0]) {
      final f = w.wait(const Duration(minutes: 1));
      clock.advance(secs(s));
      await f;
    }
    final woken = w.wait(const Duration(minutes: 1));
    await pumpEventQueue();
    cost.emit(waitUp);
    expect(await woken, isTrue);
    // The extra try made progress: a new incident starts with 0.5 s.
    w.reset();
    final next = w.wait(const Duration(minutes: 1));
    clock.advance(secs(0.5));
    await next;
  });
}
