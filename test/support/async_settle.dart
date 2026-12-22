/// The one toolkit for "let async work finish" in tests. [pumpUntil] and
/// [until] are bounded by a real-time timeout, [settleIo] by its fixed number
/// of rounds; each names what it waited for when it trips.
///
/// Pick by what the work runs on:
///  * [settleIo]: in-memory drift streams and microtasks only (a fixed number
///    of event-loop turns plus fake frames). Never for file, isolate, socket
///    or stopwatch work: that has no fixed turn count.
///  * [pumpUntil] **real-work mode** (default): the work runs on real time (a
///    file, an isolate, a drift database opened inside `runAsync`). Each round
///    lets the real event loop run, then pumps one frame of zero fake time, so
///    the wait never moves the fake clock by the speed of real I/O.
///  * [pumpUntil] **fake-time mode** (`step` and `maxFake` both given): the
///    work runs on the fake clock (timers, debounce, an animation). Each round
///    steps the fake clock by `step`, capped by `maxFake`.
///  * [until]: pure Dart tests on real I/O, isolates or timers (no widget).
///    A `testWidgets` body must pass `tester:`, or its `Future.delayed` never
///    fires in the fake zone.
///
/// Microtask-only flushes use `pumpEventQueue(times: N)` directly.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Delivers in-memory work to a widget tree: [rounds] times, runs the real
/// event loop once (`pumpEventQueue` inside `runAsync`, so drift streams
/// answer) and pumps [step] of fake time; then `pumpAndSettle` when
/// [andSettle]. For in-memory drift and microtasks only, see the file header.
// reuse-ok: test-settle-def: this is the toolkit definition
Future<void> settleIo(
  WidgetTester t, {
  int rounds = 3,
  Duration step = Duration.zero,
  bool andSettle = false,
}) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(pumpEventQueue);
    await t.pump(step);
  }
  if (andSettle) await t.pumpAndSettle();
}

/// Pumps frames until [done] holds, or fails naming [what] and the bound.
///
/// Real-work mode (default, `step` zero, no `maxFake`): each round runs the
/// real event loop once and pumps a zero-length frame; no fake time moves.
/// The bound is the real [timeout].
///
/// Fake-time mode (`step` > 0, `maxFake` required): each round also steps the
/// fake clock by [step]; fake time stays within [maxFake]. [timeout] still
/// applies in real time.
// reuse-ok: test-settle-def: this is the toolkit definition
Future<void> pumpUntil(
  WidgetTester t,
  bool Function() done, {
  Duration step = Duration.zero,
  Duration? maxFake,
  Duration timeout = const Duration(seconds: 10),
  String what = 'condition',
}) async {
  assert(
    (maxFake == null) == (step == Duration.zero),
    'pumpUntil: maxFake goes with step > 0, and step > 0 needs maxFake',
  );
  final clock = Stopwatch()..start();
  var fake = Duration.zero;
  while (true) {
    if (done()) return;
    if (clock.elapsed > timeout) {
      fail('$what not met within $timeout real time');
    }
    if (maxFake != null && fake >= maxFake) {
      fail('$what not met within $maxFake fake time');
    }
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    await t.pump(step);
    fake += step;
  }
}

/// Polls [done] (sync or async) every [interval] of real time until it holds,
/// or throws naming [what] and [timeout]. For pure Dart tests on real I/O,
/// isolates and timers; the poll interval is the toolkit's allowed sleep.
///
/// A `testWidgets` body must pass [tester]: the loop then runs inside
/// `tester.runAsync`, where `Future.delayed` really fires. Without it the
/// delay never completes in the fake zone and the deadline is never reached.
/// (Or use [pumpUntil] there.)
// reuse-ok: test-settle-def: this is the toolkit definition
Future<void> until(
  FutureOr<bool> Function() done, {
  WidgetTester? tester,
  Duration timeout = const Duration(seconds: 10),
  Duration interval = const Duration(milliseconds: 5),
  String what = 'condition',
}) async {
  Future<void> poll() async {
    final clock = Stopwatch()..start();
    while (!await done()) {
      if (clock.elapsed > timeout) {
        throw StateError('$what not met within $timeout');
      }
      // reuse-ok: test-real-sleep: toolkit: the poll interval of until itself
      await Future<void>.delayed(interval);
    }
  }

  if (tester == null) return poll();
  // runAsync reports a thrown error to the binding instead of rethrowing it:
  // carry it out so the caller sees the message.
  Object? failure;
  StackTrace? trace;
  await tester.runAsync(() async {
    try {
      await poll();
    } catch (e, st) {
      failure = e;
      trace = st;
    }
  });
  if (failure != null) Error.throwWithStackTrace(failure!, trace!);
}

/// Awaits [work] in a `testWidgets` body while stepping the fake clock. For
/// work that may yield on a timer, such as a scan slice that ran past its
/// real-time budget: awaiting it directly would never finish.
// reuse-ok: test-settle-def: this is the toolkit definition
Future<T> pumpFuture<T>(WidgetTester t, Future<T> work) async {
  var done = false;
  final result = work.whenComplete(() => done = true)..ignore();
  await pumpUntil(
    t,
    () => done,
    step: const Duration(milliseconds: 1),
    maxFake: const Duration(seconds: 5),
    what: 'future',
  );
  return result;
}
