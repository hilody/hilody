import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/data/home/home_repository.dart';
import 'package:kanaru/src/library/domain/home/home_store.dart';
import 'package:kanaru/src/library/state/home/home_refresh.dart';
import 'package:kanaru/src/library/state/home/home_store_provider.dart';

import '../../../database/support/test_db.dart';
import 'fake_home_store.dart';

const _second = Duration(seconds: 1);

void main() {
  late FakeHomeStore store;
  late DateTime now;
  late ProviderContainer container;
  late List<int> bumps;

  ProviderContainer open({HomeStore? override}) {
    container = ProviderContainer(
      overrides: [
        homeStoreProvider.overrideWithValue(override ?? store),
        homeClockProvider.overrideWithValue(() => now),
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
          .track(gate.future);
      store.plays.add(null);
      store.plays.add(null);
      await tester.pump();
      expect(bumps, isEmpty);
      gate.complete(7);
      expect(await read, 7);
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
          .track(gate.future);
      store.plays.add(null);
      gate.completeError(StateError('x'));
      await expectLater(read, throwsStateError);
      expect(bumps, [1]);
      container.dispose();
    });
  });

  group('tracks', () {
    testWidgets('the first change bumps at once, the next waits a second', (
      tester,
    ) async {
      open();
      store.tracks.add(null);
      expect(bumps, [1]);
      store.tracks.add(null);
      store.tracks.add(null);
      await tester.pump(const Duration(milliseconds: 999));
      expect(bumps, [1]);
      await tester.pump(const Duration(milliseconds: 1));
      expect(bumps, [1, 2]);
      // The second bump starts a new wait: still nothing pending after it.
      await tester.pump(_second);
      expect(bumps, [1, 2]);
      container.dispose();
    });

    testWidgets('a burst during a slow read bumps once, after it ends', (
      tester,
    ) async {
      open();
      final gate = Completer<void>();
      final read = container
          .read(homeRefreshProvider.notifier)
          .track(gate.future);
      for (var i = 0; i < 5; i++) {
        store.tracks.add(null);
      }
      await tester.pump(const Duration(seconds: 10));
      expect(bumps, isEmpty);
      gate.complete();
      await read;
      expect(bumps, [1]);
      await tester.pump(const Duration(seconds: 10));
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
          .track(gate.future);
      now = DateTime(2026, 12, 10, 8);
      container.read(homeRefreshProvider.notifier).checkDay();
      expect(bumps, isEmpty);
      gate.complete();
      await read;
      expect(bumps, [1]);
      container.dispose();
    });
  });

  group('real database', () {
    test('three plays are one bump, a checkpoint update none', () async {
      final db = openTestDb();
      addTearDown(db.close);
      final src = await addSource(db);
      final id = await addTrack(db, src, locator: 'a.flac');
      open(override: HomeRepository(db));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      for (var i = 0; i < 3; i++) {
        await addPlay(db, id, playedAt: 1000 + i);
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(bumps, [1]);
      // The recorder's ten-second checkpoint is an update, not an insert.
      await db.customStatement('UPDATE play_log SET listened_ms = 5');
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(bumps, [1]);
      container.dispose();
    });
  });
}
