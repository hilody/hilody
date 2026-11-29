import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/failure_memory.dart';
import 'package:kanaru/src/online/data/proxy/proxy_limits.dart';
import 'package:kanaru/src/playback/data/remote_open_coordinator.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

class _Clock implements OpenClock {
  DateTime time = DateTime.utc(2026, 11, 29);

  @override
  DateTime now() => time;

  @override
  Timer timer(Duration delay, void Function() callback) =>
      throw UnimplementedError();
}

RemoteFailure _f(RemoteFailureKind kind) =>
    RemoteFailure(kind, installId: 'plugin-x', sourceName: 'X');

void main() {
  late _Clock clock;
  late FailureMemory memory;

  setUp(() {
    clock = _Clock();
    memory = FailureMemory(
      clock: clock,
      limits: const ProxyLimits(failureCap: 3),
    );
  });

  test('records and reads back', () {
    final f = _f(RemoteFailureKind.track);
    memory.record('u', f, seq: 1);
    expect(memory.of('u'), same(f));
    expect(memory.of('other'), isNull);
  });

  test('expires at the TTL boundary', () {
    memory.record('u', _f(RemoteFailureKind.busy), seq: 1);
    clock.time = clock.time.add(
      const Duration(minutes: 2) - const Duration(milliseconds: 1),
    );
    expect(memory.of('u'), isNotNull);
    clock.time = clock.time.add(const Duration(milliseconds: 1));
    expect(memory.of('u'), isNull);
  });

  test('the cap drops the oldest', () {
    for (final u in ['a', 'b', 'c', 'd']) {
      memory.record(u, _f(RemoteFailureKind.track), seq: 1);
    }
    expect(memory.of('a'), isNull);
    expect(memory.of('b'), isNotNull);
    expect(memory.of('d'), isNotNull);
  });

  test('a rewrite counts as new for the cap', () {
    for (final u in ['a', 'b', 'c']) {
      memory.record(u, _f(RemoteFailureKind.track), seq: 1);
    }
    memory.record('a', _f(RemoteFailureKind.busy), seq: 2);
    memory.record('d', _f(RemoteFailureKind.track), seq: 1);
    expect(memory.of('a'), isNotNull);
    expect(memory.of('b'), isNull);
  });

  test('clearBefore removes older episodes only', () {
    memory.record('u', _f(RemoteFailureKind.track), seq: 2);
    memory.clearBefore('u', 2);
    expect(memory.of('u'), isNotNull);
    memory.clearBefore('u', 3);
    expect(memory.of('u'), isNull);
  });

  test(
    'sourceRemoved and proLocked survive a milder record of the same seq',
    () {
      for (final strong in [
        RemoteFailureKind.sourceRemoved,
        RemoteFailureKind.proLocked,
      ]) {
        memory.record('u', _f(strong), seq: 5);
        for (final mild in [
          RemoteFailureKind.track,
          RemoteFailureKind.busy,
          RemoteFailureKind.offline,
        ]) {
          memory.record('u', _f(mild), seq: 5);
          expect(memory.of('u')!.kind, strong);
        }
      }
    },
  );

  test('a later episode replaces it and an older one never does', () {
    memory.record('u', _f(RemoteFailureKind.sourceRemoved), seq: 5);
    memory.record('u', _f(RemoteFailureKind.track), seq: 4);
    expect(memory.of('u')!.kind, RemoteFailureKind.sourceRemoved);
    memory.record('u', _f(RemoteFailureKind.track), seq: 6);
    expect(memory.of('u')!.kind, RemoteFailureKind.track);
  });

  test('a cap below 1 is refused', () {
    expect(
      () => FailureMemory(limits: const ProxyLimits(failureCap: 0)),
      throwsArgumentError,
    );
  });
}
