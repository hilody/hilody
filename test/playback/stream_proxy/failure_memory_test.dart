import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/stream_proxy/failure_memory.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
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

  test('owners add up: the last one to release starts the lifetime', () {
    final a = Object();
    final b = Object();
    memory
      ..hold('u', a)
      ..hold('u', b)
      ..record('u', _f(RemoteFailureKind.busy), seq: 1)
      ..release('u', b);
    clock.time = clock.time.add(const Duration(hours: 1));
    expect(memory.of('u'), isNotNull);
    expect(memory.heldCount, 1);
    memory
      ..release('u', Object()) // not an owner: ignored
      ..release('u', a);
    expect(memory.heldCount, 0);
    clock.time = clock.time.add(const Duration(minutes: 1));
    expect(memory.of('u'), isNotNull);
    clock.time = clock.time.add(const Duration(minutes: 2));
    expect(memory.of('u'), isNull);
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

  group('holds', () {
    const owner = 'owner';

    test('a held record survives 30 minutes, then lives the TTL', () {
      memory.hold('u', owner);
      memory.record('u', _f(RemoteFailureKind.busy), seq: 1);
      clock.time = clock.time.add(const Duration(minutes: 30));
      expect(memory.of('u'), isNotNull);
      memory.release('u', owner);
      expect(memory.heldCount, 0);
      clock.time = clock.time.add(const Duration(minutes: 2, seconds: -1));
      expect(memory.of('u'), isNotNull);
      clock.time = clock.time.add(const Duration(seconds: 1));
      expect(memory.of('u'), isNull);
    });

    test('a hold before any record keeps the record that comes later', () {
      memory.hold('u', owner);
      clock.time = clock.time.add(const Duration(minutes: 10));
      memory.record('u', _f(RemoteFailureKind.track), seq: 1);
      clock.time = clock.time.add(const Duration(minutes: 10));
      expect(memory.of('u'), isNotNull);
    });

    test('a release by an old owner is ignored', () {
      memory.hold('u', 'old');
      memory.hold('u', 'new');
      memory.record('u', _f(RemoteFailureKind.busy), seq: 1);
      memory.release('u', 'old');
      expect(memory.heldCount, 1);
      clock.time = clock.time.add(const Duration(minutes: 5));
      expect(memory.of('u'), isNotNull);
    });

    test('the cap evicts the oldest unheld record and keeps held ones', () {
      memory.hold('a', owner);
      for (final u in ['a', 'b', 'c', 'd']) {
        memory.record(u, _f(RemoteFailureKind.track), seq: 1);
      }
      expect(memory.of('a'), isNotNull);
      expect(memory.of('b'), isNull);
      expect(memory.of('d'), isNotNull);
    });

    test('with every record held the new one is still added', () {
      for (final u in ['a', 'b', 'c', 'd']) {
        memory.hold(u, owner);
        memory.record(u, _f(RemoteFailureKind.track), seq: 1);
      }
      for (final u in ['a', 'b', 'c', 'd']) {
        expect(memory.of(u), isNotNull);
      }
    });
  });

  group('clearCut', () {
    test('drops a record of the same or an older episode', () {
      memory.record('u', _f(RemoteFailureKind.busy), seq: 2);
      memory.clearCut('u', 2);
      expect(memory.of('u'), isNull);
    });

    test('keeps a newer episode and a removed or locked source', () {
      memory.record('u', _f(RemoteFailureKind.track), seq: 3);
      memory.clearCut('u', 2);
      expect(memory.of('u'), isNotNull);
      memory.record('v', _f(RemoteFailureKind.sourceRemoved), seq: 1);
      memory.record('w', _f(RemoteFailureKind.proLocked), seq: 1);
      memory.clearCut('v', 9);
      memory.clearCut('w', 9);
      expect(memory.of('v'), isNotNull);
      expect(memory.of('w'), isNotNull);
    });
  });

  test('a cap below 1 is refused', () {
    expect(
      () => FailureMemory(limits: const ProxyLimits(failureCap: 0)),
      throwsArgumentError,
    );
  });
}
