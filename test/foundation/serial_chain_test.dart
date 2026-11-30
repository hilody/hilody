import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/async/serial_chain.dart';

void main() {
  test('tasks run one after another in call order', () async {
    final chain = SerialChain();
    final log = <String>[];
    final gate = Completer<void>();
    final a = chain.run(() async {
      log.add('a start');
      await gate.future;
      log.add('a end');
    });
    final b = chain.run(() async => log.add('b'));
    await pumpEventQueue();
    expect(log, ['a start']);
    gate.complete();
    await Future.wait([a, b]);
    expect(log, ['a start', 'a end', 'b']);
  });

  test('an error fails only its own task', () async {
    final chain = SerialChain();
    final bad = chain.run<void>(() async => throw StateError('x'));
    final ok = chain.run(() async => 7);
    await expectLater(bad, throwsStateError);
    expect(await ok, 7);
  });

  test(
    'the drain runs once after a burst, after the results complete',
    () async {
      var drains = 0;
      final chain = SerialChain(onDrain: () async => drains++);
      final done = <int>[];
      final futures = [
        for (var i = 0; i < 10; i++) chain.run(() async => i).then(done.add),
      ];
      await Future.wait(futures);
      await chain.whenIdle();
      expect(done, hasLength(10));
      expect(drains, 1);
      await chain.run(() async {});
      await chain.whenIdle();
      expect(drains, 2);
    },
  );

  test('a command future completes while the drain is still busy', () async {
    final gate = Completer<void>();
    final chain = SerialChain(onDrain: () => gate.future);
    await chain.run(() async {}); // completes although the drain waits
    final later = chain.run(() async => 1);
    var done = false;
    unawaited(later.then((_) => done = true));
    await pumpEventQueue();
    expect(done, isFalse, reason: 'queued behind the drain');
    gate.complete();
    expect(await later, 1);
  });

  test('a running task must not call run on its own chain (awaited)', () async {
    final chain = SerialChain();
    await expectLater(
      chain.run(() async {
        await chain.run(() async {});
      }),
      throwsA(isA<AssertionError>()),
    );
  });

  test('a running task must not call run on its own chain', () async {
    final chain = SerialChain();
    await expectLater(
      chain.run(() async {
        chain.run(() async {});
      }),
      throwsA(isA<AssertionError>()),
    );
  });

  test('a stream event during the owning task asserts', () async {
    final chain = SerialChain();
    final events = StreamController<int>();
    addTearDown(events.close);
    Object? caught;
    final gate = Completer<void>();
    await chain.run(() async {
      // Subscribed inside the task: the handler runs in the task's zone.
      events.stream.listen((_) {
        try {
          unawaited(chain.run(() async {}));
        } on Object catch (e) {
          caught = e;
        }
      });
      events.add(1);
      await pumpEventQueue();
      gate.complete();
    });
    await gate.future;
    expect(caught, isA<AssertionError>());
  });

  test(
    'a timer made inside a task may call run after the task ended',
    () async {
      final chain = SerialChain();
      final log = <String>[];
      final fired = Completer<void>();
      await chain.run(() async {
        Timer(const Duration(milliseconds: 5), () {
          unawaited(chain.run(() async => log.add('timer')));
          fired.complete();
        });
      });
      await fired.future;
      await chain.run(() async => log.add('after'));
      expect(log, ['timer', 'after']);
    },
  );

  test(
    'a subscription made inside a task works after the task ended',
    () async {
      final chain = SerialChain();
      final events = StreamController<int>();
      addTearDown(events.close);
      final seen = <int>[];
      await chain.run(() async {
        events.stream.listen(
          (v) => unawaited(chain.run(() async => seen.add(v))),
        );
      });
      events.add(1);
      events.add(2);
      await pumpEventQueue();
      await chain.whenIdle();
      expect(seen, [1, 2]);
    },
  );

  test('the drain is marked while it runs and free after it ended', () async {
    Object? during;
    final laterRan = Completer<void>();
    var drains = 0;
    late SerialChain chain;
    chain = SerialChain(
      onDrain: () async {
        if (++drains > 1) return; // the timer's own task drains again
        Timer(const Duration(milliseconds: 5), () {
          unawaited(chain.run(() async {}).then((_) => laterRan.complete()));
        });
        try {
          unawaited(chain.run(() async {}));
        } on Object catch (e) {
          during = e;
        }
      },
    );
    await chain.run(() async {});
    await laterRan.future;
    expect(during, isA<AssertionError>());
  });

  test(
    'whenSettled waits for earlier tasks, whenIdle also for later',
    () async {
      final chain = SerialChain();
      final log = <String>[];
      final gateA = Completer<void>();
      final gateB = Completer<void>();
      unawaited(
        chain.run(() async {
          await gateA.future;
          log.add('a');
        }),
      );
      final settled = chain.whenSettled().then((_) => log.add('settled'));
      final b = chain.run(() async {
        await gateB.future;
        log.add('b');
      });
      final idle = chain.whenIdle().then((_) => log.add('idle'));
      await pumpEventQueue();
      expect(log, isEmpty, reason: 'task a is still running');
      gateA.complete();
      await settled;
      expect(log, ['a', 'settled']);
      gateB.complete();
      await Future.wait([b, idle]);
      expect(log, ['a', 'settled', 'b', 'idle']);
    },
  );

  test('a task that throws still ends its marker', () async {
    final chain = SerialChain();
    final log = <String>[];
    final fired = Completer<void>();
    Object? asserted;
    final bad = chain.run<void>(() async {
      Timer(const Duration(milliseconds: 5), () {
        try {
          unawaited(chain.run(() async => log.add('timer')));
        } on Object catch (e) {
          asserted = e;
        }
        fired.complete();
      });
      throw StateError('x');
    });
    await expectLater(bad, throwsStateError);
    await fired.future;
    await chain.whenIdle();
    expect(asserted, isNull);
    expect(log, ['timer']);
  });

  test('chains do not mark each other', () async {
    final a = SerialChain();
    final b = SerialChain();
    final log = <String>[];
    await a.run(() async {
      await b.run(() async => log.add('b from a'));
    });
    await b.run(() async {
      await a.run(() async => log.add('a from b'));
    });
    expect(log, ['b from a', 'a from b']);
  });

  test('a closed chain refuses tasks but finishes queued ones', () async {
    final chain = SerialChain();
    final first = chain.run(() async => 1);
    final closing = chain.close();
    await expectLater(chain.run(() async => 2), throwsStateError);
    expect(await first, 1);
    await closing;
  });
}
