import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:kanaru/src/library/data/home/home_repository.dart';
import 'package:kanaru/src/library/domain/home/home_store.dart';
import 'package:kanaru/src/library/state/home/home_refresh.dart';
import 'package:kanaru/src/library/state/home/home_store_provider.dart';

import '../../../database/support/test_db.dart';
import '../../../support/async_settle.dart';
import 'fake_home_store.dart';

/// A batch end is handled from a zero timer, after the caller's answer.
Future<void> _afterBatch(WidgetTester tester) =>
    tester.pump(const Duration(milliseconds: 1));

void main() {
  late FakeHomeStore store;
  late DateTime now;
  late ProviderContainer container;
  late List<int> bumps;

  ProviderContainer open({HomeStore? override, HomeRefreshTiming? timing}) {
    container = ProviderContainer(
      overrides: [
        homeStoreProvider.overrideWithValue(override ?? store),
        homeClockProvider.overrideWithValue(() => now),
        if (timing != null) homeRefreshTimingProvider.overrideWithValue(timing),
      ],
    );
    bumps = [];
    // The listener keeps the auto-disposed provider alive, as a page would.
    container.listen(
      homeRefreshProvider,
      (_, next) => bumps.add(next),
      fireImmediately: false,
    );
    container.read(homeRefreshProvider);
    return container;
  }

  setUp(() {
    store = FakeHomeStore();
    now = DateTime(2026, 12, 9, 12);
  });
  tearDown(() => store.close());

  group('plays', () {
    testWidgets('a change bumps once when nothing is reading', (tester) async {
      open();
      store.plays.add(null);
      expect(bumps, [1]);
      store.plays.add(null);
      expect(bumps, [1, 2]);
      container.dispose();
    });

    testWidgets('a change during a read waits for it, then bumps once', (
      tester,
    ) async {
      open();
      final gate = Completer<int>();
      final read = container
          .read(homeRefreshProvider.notifier)
          .track(() => gate.future);
      store.plays.add(null);
      store.plays.add(null);
      await _afterBatch(tester);
      expect(bumps, isEmpty);
      gate.complete(7);
      expect(await read, 7);
      await _afterBatch(tester);
      expect(bumps, [1]);
      container.dispose();
    });

    testWidgets('a failed read still releases a waiting change', (
      tester,
    ) async {
      open();
      final gate = Completer<int>();
      final read = container
          .read(homeRefreshProvider.notifier)
          .track(() => gate.future);
      store.plays.add(null);
      gate.completeError(StateError('x'));
      await expectLater(read, throwsStateError);
      await _afterBatch(tester);
      expect(bumps, [1]);
      container.dispose();
    });
  });

  group('tracks', () {
    testWidgets('the first change bumps at once, the next waits a second '
        'after the reads it started', (tester) async {
      open();
      store.tracks.add(null);
      expect(bumps, [1]);
      // The bump made the readers read; they are quick.
      await container.read(homeRefreshProvider.notifier).track(() async {});
      await _afterBatch(tester);
      store.tracks.add(null);
      store.tracks.add(null);
      await tester.pump(const Duration(milliseconds: 998));
      expect(bumps, [1]);
      await tester.pump(const Duration(milliseconds: 2));
      expect(bumps, [1, 2]);
      container.dispose();
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('a burst during a slow read bumps once, after it ends', (
      tester,
    ) async {
      open();
      final gate = Completer<void>();
      final read = container
          .read(homeRefreshProvider.notifier)
          .track(() => gate.future);
      for (var i = 0; i < 5; i++) {
        store.tracks.add(null);
      }
      await tester.pump(const Duration(seconds: 10));
      expect(bumps, isEmpty);
      gate.complete();
      await read;
      await _afterBatch(tester);
      expect(bumps, isEmpty, reason: 'the cooldown after the batch is running');
      await tester.pump(const Duration(seconds: 1));
      expect(bumps, [1]);
      await tester.pump(const Duration(seconds: 10));
      expect(bumps, [1]);
      container.dispose();
    });

    testWidgets('an idle page holds no timer after a read batch', (
      tester,
    ) async {
      open();
      await container.read(homeRefreshProvider.notifier).track(() async {});
      await _afterBatch(tester);
      // No dispose: the binding fails the test if any timer is still pending.
      expect(bumps, isEmpty);
    });

    testWidgets('a change during the cooldown bumps once, when it ends', (
      tester,
    ) async {
      open();
      await container.read(homeRefreshProvider.notifier).track(() async {});
      await _afterBatch(tester);
      // The cooldown is the 1 s minimum; the clock moves with the fake time.
      Future<void> elapse(Duration d) async {
        now = now.add(d);
        await tester.pump(d);
      }

      await elapse(const Duration(milliseconds: 400));
      store.tracks.add(null);
      store.tracks.add(null);
      await elapse(const Duration(milliseconds: 500));
      expect(bumps, isEmpty);
      await elapse(const Duration(milliseconds: 200));
      expect(bumps, [1]);
      await elapse(const Duration(seconds: 10));
      expect(bumps, [1]);
      container.dispose();
    });

    testWidgets('a change after the cooldown ended bumps at once, no timer', (
      tester,
    ) async {
      open();
      await container.read(homeRefreshProvider.notifier).track(() async {});
      await _afterBatch(tester);
      now = now.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      store.tracks.add(null);
      expect(bumps, [1]);
      // No dispose: a pending timer would fail the test.
    });

    testWidgets('a cooldown that ends during a new batch waits for its end', (
      tester,
    ) async {
      open();
      final notifier = container.read(homeRefreshProvider.notifier);
      await notifier.track(() async {});
      await _afterBatch(tester);
      store.tracks.add(null);
      final gate = Completer<void>();
      final read = notifier.track(() => gate.future);
      // The cooldown timer fires inside the new batch: nothing bumps.
      now = now.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      expect(bumps, isEmpty);
      gate.complete();
      await read;
      await _afterBatch(tester);
      // The change that waited bumps after this batch's own cooldown (it
      // lasted as long as the batch, 2 s), once.
      await tester.pump(const Duration(milliseconds: 1500));
      expect(bumps, isEmpty);
      await tester.pump(const Duration(milliseconds: 600));
      expect(bumps, [1]);
      await tester.pump(const Duration(seconds: 10));
      expect(bumps, [1]);
      container.dispose();
    });

    testWidgets('a clock moved back cannot stretch the wait past the cap', (
      tester,
    ) async {
      open();
      await container.read(homeRefreshProvider.notifier).track(() async {});
      await _afterBatch(tester);
      // The wall clock jumps back three hours during the cooldown.
      now = now.subtract(const Duration(hours: 3));
      store.tracks.add(null);
      await tester.pump(const Duration(seconds: 5));
      expect(bumps, [1]);
      container.dispose();
    });

    testWidgets('disposing leaves no timer behind', (tester) async {
      open();
      store.tracks.add(null);
      store.tracks.add(null);
      // A cooldown is running now; the test fails if it survives dispose.
      container.dispose();
    });
  });

  group('day', () {
    testWidgets('a new local day bumps once, the same day never', (
      tester,
    ) async {
      open();
      final notifier = container.read(homeRefreshProvider.notifier);
      notifier.checkDay();
      expect(bumps, isEmpty);
      now = DateTime(2026, 12, 9, 23, 59);
      notifier.checkDay();
      expect(bumps, isEmpty);
      now = DateTime(2026, 12, 10, 0, 1);
      notifier.checkDay();
      expect(bumps, [1]);
      notifier.checkDay();
      expect(bumps, [1]);
      container.dispose();
    });

    testWidgets('a day change during a read waits for it', (tester) async {
      open();
      final gate = Completer<void>();
      final read = container
          .read(homeRefreshProvider.notifier)
          .track(() => gate.future);
      now = DateTime(2026, 12, 10, 8);
      container.read(homeRefreshProvider.notifier).checkDay();
      expect(bumps, isEmpty);
      gate.complete();
      await read;
      await _afterBatch(tester);
      expect(bumps, [1]);
      container.dispose();
      await tester.pump(const Duration(seconds: 6));
    });
  });

  group('batch rule', () {
    testWidgets('the caller has its answer before the bump', (tester) async {
      open();
      final order = <String>[];
      container.listen(homeRefreshProvider, (_, _) => order.add('bump'));
      final gate = Completer<int>();
      final read = container
          .read(homeRefreshProvider.notifier)
          .track(() => gate.future)
          .then((_) => order.add('answer'));
      store.plays.add(null);
      gate.complete(1);
      await read;
      await _afterBatch(tester);
      expect(order, ['answer', 'bump']);
      container.dispose();
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('the cooldown lasts as long as the batch took', (tester) async {
      open();
      final notifier = container.read(homeRefreshProvider.notifier);
      // A read that takes three seconds on the clock the refresh measures.
      final gate = Completer<void>();
      final read = notifier.track(() async {
        await gate.future;
        now = now.add(const Duration(seconds: 3));
      });
      gate.complete();
      await read;
      await _afterBatch(tester);
      store.tracks.add(null);
      await tester.pump(const Duration(milliseconds: 2900));
      expect(bumps, isEmpty, reason: 'still cooling down after a 3 s batch');
      await tester.pump(const Duration(milliseconds: 100));
      expect(bumps, [1]);
      container.dispose();
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('a very long batch cools down for five seconds at most', (
      tester,
    ) async {
      open();
      final notifier = container.read(homeRefreshProvider.notifier);
      final read = notifier.track(() async {
        now = now.add(const Duration(seconds: 60));
      });
      await read;
      await _afterBatch(tester);
      store.tracks.add(null);
      await tester.pump(const Duration(milliseconds: 4900));
      expect(bumps, isEmpty);
      await tester.pump(const Duration(milliseconds: 100));
      expect(bumps, [1]);
      container.dispose();
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('a read that never ends stops holding the others after 30 s', (
      tester,
    ) async {
      final lines = <String>[];
      Logger.root.level = Level.ALL;
      final sub = Logger.root.onRecord.listen((r) => lines.add(r.message));
      addTearDown(sub.cancel);
      open();
      final stuck = container
          .read(homeRefreshProvider.notifier)
          .track(() => Completer<void>().future);
      final failure = expectLater(stuck, throwsA(isA<TimeoutException>()));
      store.plays.add(null);
      await tester.pump(const Duration(seconds: 29));
      expect(bumps, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      await _afterBatch(tester);
      expect(bumps, [1]);
      await failure;
      expect(lines.where((l) => l.contains('30 s')), hasLength(1));
      container.dispose();
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('the cooldown follows the bounds the app gives it', (
      tester,
    ) async {
      open(
        timing: const HomeRefreshTiming(
          min: Duration(milliseconds: 200),
          max: Duration(seconds: 1),
        ),
      );
      await container.read(homeRefreshProvider.notifier).track(() async {});
      await _afterBatch(tester);
      store.tracks.add(null);
      await tester.pump(const Duration(milliseconds: 190));
      expect(bumps, isEmpty);
      await tester.pump(const Duration(milliseconds: 20));
      expect(bumps, [1]);
      container.dispose();
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('disposing during a read leaves no timer', (tester) async {
      open();
      unawaited(
        container
            .read(homeRefreshProvider.notifier)
            .track(() => Completer<void>().future)
            .then<void>((_) {}, onError: (Object _) {}),
      );
      container.dispose();
    });
  });

  group('real database', () {
    test('three plays are one bump', () async {
      final db = openTestDb();
      addTearDown(db.close);
      final src = await addSource(db);
      final id = await addTrack(db, src, locator: 'a.flac');
      open(override: HomeRepository(db));
      await pumpEventQueue();
      for (var i = 0; i < 3; i++) {
        await addPlay(db, id, playedAt: 1000 + i);
      }
      // The store folds the burst over 250 ms into one event.
      await until(() => bumps.isNotEmpty, what: 'the folded play event');
      await pumpEventQueue();
      expect(bumps, [1]);
      container.dispose();
    });
  });
}
