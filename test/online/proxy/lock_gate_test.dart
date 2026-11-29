import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/lock_gate.dart';

import '../../playback/support/manual_open_clock.dart';

void main() {
  late ManualOpenClock clock;
  late int calls;
  late Set<String> answer;
  late Object? error;
  Completer<Set<String>>? hang;
  late LockGate gate;

  setUp(() {
    clock = ManualOpenClock();
    calls = 0;
    answer = {};
    error = null;
    hang = null;
    gate = LockGate(() async {
      calls++;
      final h = hang;
      if (h != null) return h.future;
      final e = error;
      if (e != null) throw e;
      return answer;
    }, clock: clock);
  });
  tearDown(() {
    gate.close();
    expect(clock.pendingTimers, 0);
  });

  test('50 concurrent calls share one lockedIds call', () async {
    answer = {'b'};
    final all = await Future.wait([
      for (var i = 0; i < 50; i++) gate.locked(i.isEven ? 'a' : 'b'),
    ]);
    expect(calls, 1);
    expect(all.first, GateAnswer.free);
    expect(all[1], GateAnswer.locked);
  });

  test('a result is reused for a second, then asked again', () async {
    await gate.locked('a');
    clock.advance(const Duration(milliseconds: 900));
    await gate.locked('a');
    expect(calls, 1);
    clock.advance(const Duration(milliseconds: 200));
    await gate.locked('a');
    expect(calls, 2);
  });

  test('the locked set is exactly what the fake returns', () async {
    answer = {'oldest'};
    expect(await gate.locked('oldest'), GateAnswer.locked);
    expect(await gate.locked('newest'), GateAnswer.free);
  });

  test('a throw is unknown', () async {
    error = StateError('x');
    expect(await gate.locked('a'), GateAnswer.unknown);
    expect(gate.recent('a'), GateAnswer.unknown);
  });

  test(
    'a hang is unknown after the timeout and a late result is ignored',
    () async {
      hang = Completer();
      final answered = gate.locked('a');
      clock.advance(const Duration(seconds: 2));
      expect(await answered, GateAnswer.unknown);
      hang!.complete({'a'});
      await Future<void>.delayed(Duration.zero);
      expect(gate.recent('a'), GateAnswer.unknown);
    },
  );

  test('recent never calls and expires after the reuse window', () async {
    expect(gate.recent('a'), GateAnswer.unknown);
    expect(calls, 0);
    answer = {'a'};
    await gate.locked('a');
    expect(gate.recent('a'), GateAnswer.locked);
    clock.advance(const Duration(seconds: 2));
    expect(gate.recent('a'), GateAnswer.unknown);
    expect(calls, 1);
  });

  test('a closed gate answers unknown and leaves no timer', () async {
    hang = Completer();
    final pending = gate.locked('a');
    gate.close();
    expect(await pending, GateAnswer.unknown);
    expect(await gate.locked('a'), GateAnswer.unknown);
  });
}
