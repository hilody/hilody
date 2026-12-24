import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/run/install_run_queue.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';

T _ran<T>(QueueResult<T> r) => (r as QueueRan<T>).value;

void main() {
  late InstallRunQueue queue;
  setUp(() => queue = InstallRunQueue());

  test('bodies of one install never overlap', () async {
    var active = 0;
    var most = 0;
    final gates = [Completer<void>(), Completer<void>(), Completer<void>()];
    final results = [
      for (var i = 0; i < 3; i++)
        queue.run('a', (_) async {
          active++;
          if (active > most) most = active;
          await gates[i].future;
          active--;
          return i;
        }),
    ];
    for (final g in gates) {
      await pumpEventQueue();
      expect(active, 1);
      g.complete();
    }
    expect((await Future.wait(results)).map(_ran), [0, 1, 2]);
    expect(most, 1);
  });

  test('two installs run at once', () async {
    final gate = Completer<void>();
    var started = 0;
    final a = queue.run('a', (_) async {
      started++;
      await gate.future;
    });
    final b = queue.run('b', (_) async {
      started++;
      await gate.future;
    });
    await pumpEventQueue();
    expect(started, 2);
    gate.complete();
    await Future.wait([a, b]);
  });

  test(
    'priority goes ahead of normal waiters, behind the body in flight',
    () async {
      final order = <String>[];
      final gate = Completer<void>();
      final first = queue.run('a', (_) async {
        order.add('first');
        await gate.future;
      });
      final normal = queue.run('a', (_) async => order.add('normal'));
      final p1 = queue.run('a', (_) async => order.add('p1'), priority: true);
      final p2 = queue.run('a', (_) async => order.add('p2'), priority: true);
      await pumpEventQueue();
      expect(order, ['first']);
      gate.complete();
      await Future.wait([first, normal, p1, p2]);
      expect(order, ['first', 'p1', 'p2', 'normal']);
    },
  );

  test(
    'cancel while waiting: null, body never called, queue moves on',
    () async {
      final gate = Completer<void>();
      final first = queue.run('a', (_) => gate.future);
      final cancel = RunCancel();
      var ran = false;
      final waiting = queue.run('a', (_) async => ran = true, cancel: cancel);
      var third = false;
      final next = queue.run('a', (_) async => third = true);
      await pumpEventQueue();
      cancel.cancel();
      expect(await waiting, isA<QueueCancelled<bool>>());
      gate.complete();
      await Future.wait([first, next]);
      expect(ran, isFalse);
      expect(third, isTrue);
      expect(cancel.listenerCount, 0);
    },
  );

  testWidgets('a waiter past maxWait leaves the queue and throws', (
    tester,
  ) async {
    final gate = Completer<void>();
    final first = queue.run('a', (_) => gate.future);
    var ran = false;
    Object? error;
    unawaited(
      queue
          .run(
            'a',
            (_) async => ran = true,
            maxWait: const Duration(seconds: 5),
          )
          .then<void>((_) {}, onError: (Object e) => error = e),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(error, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(error, isA<QueueWaitExceeded>());
    gate.complete();
    await first;
    await tester.pump();
    expect(ran, isFalse);
    expect(queue.isIdle('a'), isTrue);
  });

  testWidgets('maxWait neither cuts a body in flight nor a waiter served', (
    tester,
  ) async {
    final gate = Completer<void>();
    final first = queue.run(
      'a',
      (_) => gate.future,
      maxWait: const Duration(seconds: 1),
    );
    int? second;
    unawaited(
      queue
          .run('a', (_) async => 2, maxWait: const Duration(seconds: 5))
          .then((v) => second = _ran(v)),
    );
    await tester.pump(const Duration(seconds: 3));
    gate.complete();
    await first;
    await tester.pump(const Duration(seconds: 10));
    expect(second, 2);
    expect(queue.isIdle('a'), isTrue);
  });

  test('an already cancelled token never runs', () async {
    final cancel = RunCancel()..cancel();
    var ran = false;
    expect(
      await queue.run('a', (_) async => ran = true, cancel: cancel),
      isA<QueueCancelled<bool>>(),
    );
    expect(ran, isFalse);
    expect(queue.isIdle('a'), isTrue);
  });

  test('a throwing body rethrows and frees the slot', () async {
    final failing = queue.run<int>('a', (_) async => throw StateError('x'));
    final after = queue.run('a', (_) async => 7);
    await expectLater(failing, throwsStateError);
    expect(_ran(await after), 7);
  });

  test('map is empty after everything finished', () async {
    expect(queue.isIdle('a'), isTrue);
    final f = queue.run('a', (_) async => 1);
    expect(queue.isIdle('a'), isFalse);
    await f;
    expect(queue.isIdle('a'), isTrue);
    final c = RunCancel();
    final gate = Completer<void>();
    final held = queue.run('a', (_) => gate.future);
    final w = queue.run('a', (_) async {}, cancel: c);
    c.cancel();
    await w;
    gate.complete();
    await held;
    expect(queue.isIdle('a'), isTrue);
  });

  group('turn token and cut', () {
    // Ends with 'cut' when its turn token is cancelled.
    Future<String> endsOnCut(RunCancel turn) {
      final done = Completer<String>();
      turn.listen(() => done.complete('cut'));
      return done.future;
    }

    bool wasCut(String r) => r == 'cut';

    test('the turn token is linked to the caller and unlinked after', () async {
      final cancel = RunCancel();
      var inside = -1;
      for (var i = 0; i < 3; i++) {
        await queue.run('a', (turn) async {
          inside = cancel.listenerCount;
          return i;
        }, cancel: cancel);
        expect(cancel.listenerCount, 0);
      }
      expect(inside, 1);
    });

    test('the caller cancelling cancels the turn of the body', () async {
      final cancel = RunCancel();
      late RunCancel seen;
      final run = queue.run<String>('a', (turn) {
        seen = turn;
        return endsOnCut(turn);
      }, cancel: cancel);
      await pumpEventQueue();
      cancel.cancel();
      expect(seen.isCancelled, isTrue);
      expect(_ran(await run), 'cut');
      expect(cancel.listenerCount, 0);
    });

    testWidgets('an urgent waiter cuts a long body within a moment', (
      tester,
    ) async {
      var urgentRan = false;
      var runs = 0;
      final long = queue.run<String>('a', (turn) {
        if (++runs > 1) return Future.value('again');
        final done = Completer<String>();
        final timer = Timer(const Duration(seconds: 20), () {
          done.complete('late');
        });
        turn.listen(() {
          timer.cancel();
          done.complete('cut');
        });
        return done.future;
      }, preemptedIf: wasCut);
      await tester.pump(const Duration(seconds: 1));
      final urgent = queue.run(
        'a',
        (_) async {
          urgentRan = true;
          return 'u';
        },
        priority: true,
        urgent: true,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(urgentRan, isTrue);
      await Future.wait([long, urgent]);
    });

    test('an urgent waiter goes ahead of a queued non-urgent priority one, '
        'urgent ones keep their order', () async {
      final order = <String>[];
      final gate = Completer<void>();
      final first = queue.run('a', (_) async {
        await gate.future;
        return 0;
      });
      Future<QueueResult<int>> add(String n, {required bool urgent}) =>
          queue.run(
            'a',
            (_) async {
              order.add(n);
              return 0;
            },
            priority: true,
            urgent: urgent,
          );
      final all = [
        add('prefetch', urgent: false),
        add('u1', urgent: true),
        add('u2', urgent: true),
      ];
      gate.complete();
      await Future.wait([first, ...all]);
      expect(order, ['u1', 'u2', 'prefetch']);
    });

    test('a cut body runs again after the urgent waiter, before the '
        'waiters queued earlier', () async {
      final order = <String>[];
      var runs = 0;
      final cutOnce = queue.run<String>('a', (turn) {
        order.add('a${++runs}');
        return runs == 1 ? endsOnCut(turn) : Future.value('done');
      }, preemptedIf: wasCut);
      final browse = queue.run('a', (_) async {
        order.add('browse');
        return 'b';
      });
      await pumpEventQueue();
      final urgent = queue.run(
        'a',
        (_) async {
          order.add('urgent');
          return 'u';
        },
        priority: true,
        urgent: true,
      );
      final results = await Future.wait([cutOnce, browse, urgent]);
      expect(order, ['a1', 'urgent', 'a2', 'browse']);
      expect(_ran(results[0]), 'done');
    });

    test('cut by one song after another: runs again until it is not', () async {
      var runs = 0;
      final result = queue.run<String>(
        'a',
        (turn) => ++runs <= 20 ? endsOnCut(turn) : Future.value('done'),
        preemptedIf: wasCut,
      );
      for (var i = 1; i <= 20; i++) {
        await pumpEventQueue();
        expect(runs, i);
        await queue.run('a', (_) async => 'u$i', priority: true, urgent: true);
      }
      expect(_ran(await result), 'done');
      expect(runs, 21);
      expect(queue.isIdle('a'), isTrue);
    });

    test('the caller cancelling between two runs ends it', () async {
      var runs = 0;
      final cancel = RunCancel();
      final gate = Completer<void>();
      final result = queue.run<String>(
        'a',
        (turn) {
          runs++;
          return endsOnCut(turn);
        },
        preemptedIf: wasCut,
        cancel: cancel,
      );
      await pumpEventQueue();
      await queue.run('a', (_) async => 'u1', priority: true, urgent: true);
      await pumpEventQueue();
      final song = queue.run(
        'a',
        (_) => gate.future,
        priority: true,
        urgent: true,
      );
      await pumpEventQueue();
      cancel.cancel();
      expect(await result, isA<QueueCancelled<String>>());
      gate.complete();
      await song;
      expect(runs, 2);
      expect(queue.isIdle('a'), isTrue);
    });

    test('a priority waiter that is not urgent never cuts', () async {
      final gate = Completer<String>();
      late RunCancel seen;
      final body = queue.run<String>('a', (turn) {
        seen = turn;
        return gate.future;
      }, preemptedIf: wasCut);
      await pumpEventQueue();
      final prefetch = queue.run('a', (_) async => 'p', priority: true);
      await pumpEventQueue();
      expect(seen.isCancelled, isFalse);
      gate.complete('ok');
      expect(_ran(await body), 'ok');
      await prefetch;
    });

    test('a body that is not preemptible is never cut', () async {
      final gate = Completer<String>();
      late RunCancel seen;
      final body = queue.run<String>('a', (turn) {
        seen = turn;
        return gate.future;
      });
      await pumpEventQueue();
      final urgent = queue.run(
        'a',
        (_) async => 'u',
        priority: true,
        urgent: true,
      );
      await pumpEventQueue();
      expect(seen.isCancelled, isFalse);
      gate.complete('ok');
      expect(_ran(await body), 'ok');
      await urgent;
    });

    test('the caller cancelling and the cut together: its own result, no '
        're-run', () async {
      final cancel = RunCancel();
      var runs = 0;
      final body = queue.run<String>(
        'a',
        (turn) {
          runs++;
          return endsOnCut(turn);
        },
        preemptedIf: wasCut,
        cancel: cancel,
      );
      await pumpEventQueue();
      cancel.cancel();
      final urgent = queue.run(
        'a',
        (_) async => 'u',
        priority: true,
        urgent: true,
      );
      expect(_ran(await body), 'cut');
      await urgent;
      expect(runs, 1);
      expect(cancel.listenerCount, 0);
    });

    test(
      'a body that finished as the cut landed is kept, not re-run',
      () async {
        final gate = Completer<String>();
        var runs = 0;
        final body = queue.run<String>('a', (turn) {
          runs++;
          return gate.future;
        }, preemptedIf: wasCut);
        await pumpEventQueue();
        final urgent = queue.run(
          'a',
          (_) async => 'u',
          priority: true,
          urgent: true,
        );
        gate.complete('finished');
        expect(_ran(await body), 'finished');
        await urgent;
        expect(runs, 1);
      },
    );

    test(
      'cancelled while waiting to run again: cancelled, slot freed',
      () async {
        final cancel = RunCancel();
        final gate = Completer<void>();
        var runs = 0;
        final body = queue.run<String>(
          'a',
          (turn) {
            runs++;
            return endsOnCut(turn);
          },
          preemptedIf: wasCut,
          cancel: cancel,
        );
        await pumpEventQueue();
        final urgent = queue.run(
          'a',
          (_) async {
            await gate.future;
            return 'u';
          },
          priority: true,
          urgent: true,
        );
        await pumpEventQueue();
        cancel.cancel();
        expect(await body, isA<QueueCancelled<String>>());
        gate.complete();
        await urgent;
        expect(runs, 1);
        expect(cancel.listenerCount, 0);
        expect(queue.isIdle('a'), isTrue);
      },
    );

    test(
      'a predicate that throws keeps the result and frees the slot',
      () async {
        final gate = Completer<void>();
        final body = queue.run<String>('a', (turn) async {
          await gate.future;
          return 'cut';
        }, preemptedIf: (_) => throw StateError('bad predicate'));
        await pumpEventQueue();
        var next = false;
        final urgent = queue.run(
          'a',
          (_) async {
            next = true;
            return 'u';
          },
          priority: true,
          urgent: true,
        );
        gate.complete();
        expect(_ran(await body), 'cut');
        await urgent;
        expect(next, isTrue);
        expect(queue.isIdle('a'), isTrue);
      },
    );
  });
  group('a body that yields to priority', () {
    Future<String> endsOnCut(RunCancel turn) {
      final done = Completer<String>();
      turn.listen(() => done.complete('cut'));
      return done.future;
    }

    bool wasCut(String r) => r == 'cut';

    Future<QueueResult<String>> yielding(
      Future<String> Function(RunCancel turn) body, {
      Duration? maxWait,
    }) => queue.run<String>(
      'a',
      body,
      preemptedIf: wasCut,
      yieldsToPriority: true,
      maxWait: maxWait,
    );

    test('a waiting stream runs before a waiting yielding body', () async {
      final order = <String>[];
      final gate = Completer<void>();
      final first = queue.run('a', (_) async {
        await gate.future;
        return 0;
      });
      final lyrics = yielding((_) async {
        order.add('lyrics');
        return 'ok';
      });
      final stream = queue.run('a', (_) async {
        order.add('stream');
        return 0;
      }, priority: true);
      gate.complete();
      await Future.wait([first, lyrics, stream]);
      expect(order, ['stream', 'lyrics']);
    });

    test('a non-urgent priority waiter cuts it once; it runs again', () async {
      var runs = 0;
      final order = <String>[];
      final lyrics = yielding((turn) {
        order.add('lyrics${++runs}');
        return runs == 1 ? endsOnCut(turn) : Future.value('done');
      });
      await pumpEventQueue();
      final stream = queue.run('a', (_) async {
        order.add('stream');
        return 0;
      }, priority: true);
      final result = await lyrics;
      await stream;
      expect(_ran(result), 'done');
      expect(order, ['lyrics1', 'stream', 'lyrics2']);
    });

    test('cut a second time: preempted, not run a third time', () async {
      var runs = 0;
      final gate = Completer<void>();
      final lyrics = yielding((turn) {
        runs++;
        return endsOnCut(turn);
      });
      await pumpEventQueue();
      final first = queue.run('a', (_) async {
        await gate.future;
        return 0;
      }, priority: true);
      await pumpEventQueue();
      gate.complete();
      await first;
      await pumpEventQueue();
      expect(runs, 2);
      final second = queue.run('a', (_) async => 0, priority: true);
      expect(await lyrics, isA<QueuePreempted<String>>());
      await second;
      expect(runs, 2);
      expect(queue.isIdle('a'), isTrue);
    });

    testWidgets('cut once, streams keep coming: the second wait ends at '
        'maxWait', (tester) async {
      var runs = 0;
      final gate = Completer<void>();
      Object? error;
      QueueResult<String>? result;
      unawaited(
        yielding(
          (turn) {
            runs++;
            return endsOnCut(turn);
          },
          maxWait: const Duration(seconds: 10),
        ).then<void>((r) => result = r, onError: (Object e) => error = e),
      );
      await tester.pump();
      final streams = [queue.run('a', (_) => gate.future, priority: true)];
      await tester.pump(const Duration(seconds: 8));
      streams.add(queue.run('a', (_) async {}, priority: true));
      expect(error, isNull);
      await tester.pump(const Duration(seconds: 3));
      expect(error, isA<QueueWaitExceeded>());
      expect(result, isNull);
      expect(runs, 1);
      gate.complete();
      await Future.wait(streams);
      expect(queue.isIdle('a'), isTrue);
    });

    test(
      'a priority waiter that joined before the body started cuts it',
      () async {
        var runs = 0;
        final order = <String>[];
        final gate = Completer<void>();
        final holder = queue.run('a', (_) => gate.future);
        final lyrics = yielding((turn) {
          order.add('lyrics${++runs}');
          return runs == 1 ? endsOnCut(turn) : Future.value('done');
        });
        await pumpEventQueue();
        late Future<QueueResult<int>> stream;
        gate.complete();
        // Runs right after the holder released the slot and before the body
        // of the next call has started.
        scheduleMicrotask(() {
          stream = queue.run('a', (_) async {
            order.add('stream');
            return 0;
          }, priority: true);
        });
        expect(_ran(await lyrics), 'done');
        await Future.wait([holder, stream]);
        expect(order, ['lyrics1', 'stream', 'lyrics2']);
      },
    );

    test(
      'a non-urgent stream does not cut a body that does not yield',
      () async {
        final order = <String>[];
        final gate = Completer<void>();
        final search = queue.run<String>('a', (turn) async {
          await gate.future;
          order.add(turn.isCancelled ? 'cut' : 'search');
          return 'search';
        }, preemptedIf: wasCut);
        await pumpEventQueue();
        final stream = queue.run('a', (_) async {
          order.add('stream');
          return 0;
        }, priority: true);
        await pumpEventQueue();
        gate.complete();
        await Future.wait([search, stream]);
        expect(order, ['search', 'stream']);
      },
    );
  });
}
