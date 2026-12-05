import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/cache/cover_job_queue.dart';

void main() {
  test('ten requests run four at a time', () async {
    final queue = CoverJobQueue();
    final slots = [for (var i = 0; i < 10; i++) queue.request()];
    final granted = <int>[];
    for (var i = 0; i < slots.length; i++) {
      slots[i].granted.then((ok) {
        if (ok) granted.add(i);
      });
    }
    await pumpEventQueue();
    expect(granted, [0, 1, 2, 3]);
    expect(queue.running, 4);
    expect(queue.waiting, 6);
    slots[0].release();
    await pumpEventQueue();
    expect(granted, [0, 1, 2, 3, 4]);
    expect(queue.running, 4);
  });

  test('an urgent request goes before waiting ordinary ones', () async {
    final queue = CoverJobQueue(maxRunning: 1);
    final first = queue.request();
    final a = queue.request();
    final b = queue.request();
    final urgent = queue.request(urgent: true);
    final urgent2 = queue.request(urgent: true);
    first.release();
    final order = <String>[];
    for (final (name, slot) in [
      ('a', a),
      ('b', b),
      ('u1', urgent),
      ('u2', urgent2),
    ]) {
      slot.granted.then((ok) {
        if (ok) {
          order.add(name);
          slot.release();
        }
      });
    }
    await pumpEventQueue();
    expect(order, ['u1', 'u2', 'a', 'b']);
  });

  test('a request released before its turn is never granted', () async {
    final queue = CoverJobQueue(maxRunning: 1);
    final first = queue.request();
    final waiting = queue.request();
    waiting.release();
    expect(await waiting.granted, isFalse);
    expect(queue.waiting, 0);
    first.release();
    expect(queue.running, 0);
  });

  test('releasing twice frees one place only', () async {
    final queue = CoverJobQueue(maxRunning: 1);
    final a = queue.request();
    final b = queue.request();
    a.release();
    a.release();
    expect(await b.granted, isTrue);
    final c = queue.request();
    expect(queue.running, 1);
    expect(queue.waiting, 1);
    b.release();
    expect(await c.granted, isTrue);
  });

  test(
    'promote moves a waiting ordinary slot behind the urgent ones',
    () async {
      final queue = CoverJobQueue(maxRunning: 1);
      final first = queue.request();
      final a = queue.request();
      final b = queue.request();
      final u = queue.request(urgent: true);
      queue.promote(b);
      expect(b.urgent, isTrue);
      first.release();
      final order = <String>[];
      for (final (name, slot) in [('a', a), ('b', b), ('u', u)]) {
        slot.granted.then((ok) {
          if (ok) {
            order.add(name);
            slot.release();
          }
        });
      }
      await pumpEventQueue();
      expect(order, ['u', 'b', 'a']);
    },
  );

  test('promote leaves a running or released slot alone', () async {
    final queue = CoverJobQueue(maxRunning: 1);
    final running = queue.request();
    final waiting = queue.request();
    waiting.release();
    queue.promote(running);
    queue.promote(waiting);
    expect(running.urgent, isFalse);
    expect(waiting.urgent, isFalse);
    expect(queue.waiting, 0);
    expect(queue.running, 1);
  });
}
