import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/state/seek_skin_queue.dart';

void main() {
  test('runs at most two jobs at once, the rest wait in order', () async {
    final queue = SeekSkinQueue();
    final gates = List.generate(4, (_) => Completer<void>());
    final started = <int>[];
    final done = [
      for (var i = 0; i < 4; i++)
        queue.run(() async {
          started.add(i);
          await gates[i].future;
          return i;
        }, isCancelled: () => false),
    ];
    await Future<void>.delayed(Duration.zero);
    expect(started, [0, 1]);
    expect(queue.running, 2);
    expect(queue.waiting, 2);

    gates[1].complete();
    await Future<void>.delayed(Duration.zero);
    expect(started, [0, 1, 2]);
    gates[0].complete();
    gates[2].complete();
    gates[3].complete();
    expect(await Future.wait(done), [0, 1, 2, 3]);
    expect(queue.running, 0);
  });

  test('a waiting job that is cancelled never starts', () async {
    final queue = SeekSkinQueue();
    final gate = Completer<void>();
    var cancelled = false;
    var ran = false;
    final a = queue.run(() => gate.future, isCancelled: () => false);
    final b = queue.run(() => gate.future, isCancelled: () => false);
    final c = queue.run(() async {
      ran = true;
      return 1;
    }, isCancelled: () => cancelled);
    cancelled = true;
    gate.complete();
    await Future.wait([a, b]);
    expect(await c, isNull);
    expect(ran, isFalse);
    expect(queue.running, 0);
  });

  test('a throwing job frees its slot and completes with its error', () async {
    final queue = SeekSkinQueue(limit: 1);
    final bad = queue.run<int>(
      () async => throw StateError('x'),
      isCancelled: () => false,
    );
    final ok = queue.run(() async => 7, isCancelled: () => false);
    await expectLater(bad, throwsStateError);
    expect(await ok, 7);
    expect(queue.running, 0);
  });

  test('a job that throws synchronously frees its slot', () async {
    final queue = SeekSkinQueue(limit: 1);
    final bad = queue.run<int>(
      () => throw StateError('sync'),
      isCancelled: () => false,
    );
    final ok = queue.run(() async => 3, isCancelled: () => false);
    await expectLater(bad, throwsStateError);
    expect(await ok, 3);
    expect(queue.running, 0);
  });
}
