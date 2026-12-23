import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/state/device_memory_provider.dart';
import 'package:hilody/src/plugins/data/run/run_admission.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';

import '../data/install_test_support.dart' show turns;

void main() {
  test('takes slots up to the limit and queues the rest in order', () async {
    final admission = RunAdmission(slots: 2);
    final a = (await admission.acquire())!;
    final b = (await admission.acquire())!;
    final order = <String>[];
    final c = admission.acquire().then((s) {
      order.add('c');
      return s!;
    });
    final d = admission.acquire().then((s) {
      order.add('d');
      return s!;
    });
    await turns();
    expect(admission.inUse, 2);
    expect(admission.waiting, 2);
    expect(order, isEmpty);

    a.release();
    final slotC = await c;
    expect(order, ['c']);
    expect(admission.inUse, 2, reason: 'the freed slot moved to c');

    b.release();
    final slotD = await d;
    expect(order, ['c', 'd']);
    slotC.release();
    slotD.release();
    expect(admission.inUse, 0);
  });

  test('release is idempotent', () async {
    final admission = RunAdmission(slots: 1);
    final slot = (await admission.acquire())!;
    slot.release();
    slot.release();
    expect(admission.inUse, 0);
    final again = (await admission.acquire())!;
    final blocked = admission.acquire();
    slot.release(); // stale handle: must not free `again`
    await turns();
    expect(admission.waiting, 1);
    again.release();
    (await blocked)!.release();
  });

  test('an aborted waiter leaves the queue and holds nothing', () async {
    final admission = RunAdmission(slots: 1);
    final held = (await admission.acquire())!;
    final abort = RunCancel();
    final waiter = admission.acquire(abort: abort);
    final next = admission.acquire();
    await turns();
    abort.cancel();
    expect(await waiter, isNull);
    expect(admission.waiting, 1);

    held.release();
    final slot = await next;
    expect(slot, isNotNull);
    expect(admission.inUse, 1);
    slot!.release();
    expect(admission.inUse, 0);
  });

  test('an abort that came before returns at once', () async {
    final admission = RunAdmission(slots: 1);
    final abort = RunCancel()..cancel();
    expect(await admission.acquire(abort: abort), isNull);
    expect(admission.inUse, 0);
  });

  group('acquireWithin', () {
    test('grants a free slot and a slot freed in time', () async {
      final admission = RunAdmission(slots: 1);
      final free = await admission.acquireWithin(const Duration(seconds: 1));
      final held = (free as AdmissionGranted).slot;

      final waiting = admission.acquireWithin(const Duration(seconds: 5));
      await turns();
      held.release();

      final granted = await waiting as AdmissionGranted;
      expect(admission.inUse, 1);
      granted.slot.release();
      expect(admission.inUse, 0);
    });

    test('times out without holding anything', () async {
      final admission = RunAdmission(slots: 1);
      final held = (await admission.acquire())!;

      final result = await admission.acquireWithin(
        const Duration(milliseconds: 30),
      );

      expect(result, isA<AdmissionTimedOut>());
      expect(admission.waiting, 0);
      held.release();
      expect(admission.inUse, 0);
    });

    test('an abort ends the wait as aborted, before and during', () async {
      final admission = RunAdmission(slots: 1);
      final held = (await admission.acquire())!;
      final before = RunCancel()..cancel();
      expect(
        await admission.acquireWithin(
          const Duration(seconds: 1),
          abort: before,
        ),
        isA<AdmissionAborted>(),
      );

      final during = RunCancel();
      final waiting = admission.acquireWithin(
        const Duration(seconds: 5),
        abort: during,
      );
      await turns();
      during.cancel();
      expect(await waiting, isA<AdmissionAborted>());
      expect(admission.waiting, 0);
      held.release();
    });
  });

  group('priority', () {
    test(
      'a freed slot goes to priority waiters first, FIFO among them',
      () async {
        final admission = RunAdmission(slots: 1);
        final held = (await admission.acquire())!;
        final order = <String>[];
        Future<RunSlot> wait(String n, {bool priority = false}) =>
            admission.acquire(priority: priority).then((s) {
              order.add(n);
              return s!;
            });
        final a = wait('a');
        final b = wait('b');
        final p1 = wait('p1', priority: true);
        final p2 = wait('p2', priority: true);
        await turns();
        expect(admission.waiting, 4);
        held.release();
        (await p1).release();
        (await p2).release();
        (await a).release();
        (await b).release();
        expect(order, ['p1', 'p2', 'a', 'b']);
        expect(admission.inUse, 0);
      },
    );

    test(
      'a released slot goes to the priority waiter, not a newcomer',
      () async {
        final admission = RunAdmission(slots: 1);
        final held = (await admission.acquire())!;
        final p = admission.acquire(priority: true);
        held.release();
        // Arrives in the same tick as the release.
        final newcomer = admission.acquire();
        final slot = (await p)!;
        expect(admission.inUse, 1);
        expect(admission.waiting, 1);
        slot.release();
        (await newcomer)!.release();
        expect(admission.inUse, 0);
      },
    );

    test('a priority grant racing the timer never leaks the slot', () async {
      final admission = RunAdmission(slots: 1);
      final held = (await admission.acquire())!;
      final waiting = admission.acquireWithin(
        const Duration(milliseconds: 20),
        priority: true,
      );
      // reuse-ok: test-real-sleep: clock-under-test: the real timer of acquireWithin (20 ms) races the release on purpose; both outcomes are checked
      await Future<void>.delayed(const Duration(milliseconds: 20));
      held.release();
      final result = await waiting;
      if (result is AdmissionTimedOut) {
        expect(admission.inUse, 0);
      } else {
        expect(admission.inUse, 1);
        (result as AdmissionGranted).slot.release();
        expect(admission.inUse, 0);
      }
    });

    test('timeout: busy, nothing held, queue back as before', () async {
      final admission = RunAdmission(slots: 1);
      final held = (await admission.acquire())!;
      final normal = admission.acquire();
      final result = await admission.acquireWithin(
        const Duration(milliseconds: 30),
        priority: true,
      );
      expect(result, isA<AdmissionTimedOut>());
      expect(admission.inUse, 1);
      expect(admission.waiting, 1);
      held.release();
      (await normal)!.release();
      expect(admission.inUse, 0);
    });

    test('cancel removes a waiter from its own queue only', () async {
      final admission = RunAdmission(slots: 1);
      final held = (await admission.acquire())!;
      final abort = RunCancel();
      final p = admission.acquire(abort: abort, priority: true);
      final normal = admission.acquire();
      await turns();
      abort.cancel();
      expect(await p, isNull);
      expect(admission.waiting, 1);
      held.release();
      (await normal)!.release();
      expect(admission.inUse, 0);
    });
  });

  test('by default every runtime worker has a slot, none reserved', () {
    expect(runtimeWorkerCount, 12);
    expect(RunAdmission().slots, 12);
    expect(RunAdmission().reserved, 0);
  });

  test('a device with little or unknown memory runs eight at once', () {
    expect(runSlotsFor(null), 8);
    expect(runSlotsFor(3708), 8); // sold as 4 GB
    expect(runSlotsFor(5119), 8);
    expect(runSlotsFor(5120), 12);
    expect(runSlotsFor(5500), 12); // sold as 6 GB
  });

  test('the app sizes its slots by memory and keeps one for playback', () {
    for (final (memoryMb, slots) in [(3708, 8), (null, 8), (6000, 12)]) {
      final c = ProviderContainer.test(
        overrides: [deviceMemoryMbProvider.overrideWithValue(memoryMb)],
      );
      final admission = c.read(runAdmissionProvider);
      expect(admission.slots, slots, reason: '$memoryMb MiB');
      expect(admission.reserved, 1);
    }
  });

  test('without a reserve every slot goes to ordinary runs', () async {
    for (final slots in [1, 3]) {
      final admission = RunAdmission(slots: slots);
      final held = [
        for (var i = 0; i < slots; i++) (await admission.acquire())!,
      ];
      expect(admission.inUse, slots);
      for (final slot in held) {
        slot.release();
      }
    }
  });

  group('reserved slot', () {
    late RunAdmission admission;
    late RunSlot first;
    late RunSlot second;

    // Three slots, one reserved: two ordinary runs fill the open ones.
    setUp(() async {
      admission = RunAdmission(slots: 3, reserved: 1);
      first = (await admission.acquire())!;
      second = (await admission.acquire())!;
    });

    test('only a playback run takes it, past every waiter', () async {
      final normal = admission.acquire();
      final urgent = admission.acquire(priority: true);
      await turns();
      expect(admission.inUse, 2);
      expect(admission.waiting, 2);

      final play = (await admission.acquire(forPlayback: true))!;
      expect(admission.inUse, 3);
      expect(admission.waiting, 2);

      // The reserved slot comes back: it stays free, nobody is woken.
      play.release();
      await turns();
      expect(admission.inUse, 2);
      expect(admission.waiting, 2);

      first.release();
      (await urgent)!.release();
      (await normal)!.release();
      second.release();
      expect(admission.inUse, 0);
    });

    test('a waiter starts once the runs in the way are gone', () async {
      final play = (await admission.acquire(forPlayback: true))!;
      var started = false;
      final normal = admission.acquire().then((s) {
        started = true;
        return s!;
      });
      // An ordinary slot comes back while the playback run holds one: still
      // two in use, which is all an ordinary run may see.
      first.release();
      await turns();
      expect(started, isFalse);
      play.release();
      (await normal).release();
      second.release();
      expect(admission.inUse, 0);
    });

    test('a freed slot goes to playback, then urgent, then normal', () async {
      final play = (await admission.acquire(forPlayback: true))!;
      final order = <String>[];
      Future<RunSlot> wait(
        String name, {
        bool priority = false,
        bool forPlayback = false,
      }) => admission
          .acquire(priority: priority, forPlayback: forPlayback)
          .then((s) {
            order.add(name);
            return s!;
          });
      final normal = wait('normal');
      final urgent = wait('urgent', priority: true);
      final next = wait('play', priority: true, forPlayback: true);
      await turns();
      expect(admission.waiting, 3);

      first.release();
      final nextSlot = await next;
      expect(order, ['play']);
      second.release();
      nextSlot.release();
      (await urgent).release();
      (await normal).release();
      play.release();
      expect(order, ['play', 'urgent', 'normal']);
      expect(admission.inUse, 0);
    });

    test('a cancelled playback wait loses no slot', () async {
      final play = (await admission.acquire(forPlayback: true))!;
      final abort = RunCancel();
      final waiting = admission.acquireWithin(
        const Duration(seconds: 5),
        abort: abort,
        forPlayback: true,
      );
      await turns();
      expect(admission.waiting, 1);
      abort.cancel();
      expect(await waiting, isA<AdmissionAborted>());
      expect(admission.waiting, 0);
      expect(admission.inUse, 3);

      play.release();
      final again = (await admission.acquire(forPlayback: true))!;
      expect(admission.inUse, 3);
      again.release();
      first.release();
      second.release();
      expect(admission.inUse, 0);
    });
  });
}
