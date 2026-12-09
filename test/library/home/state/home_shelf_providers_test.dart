import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/home/home_windows.dart';
import 'package:kanaru/src/library/state/home/home_shelf_providers.dart';
import 'package:kanaru/src/library/state/home/home_store_provider.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:logging/logging.dart';

import 'fake_home_store.dart';

void main() {
  late FakeHomeStore store;
  late DateTime now;
  late ProviderContainer container;

  ProviderContainer open() => container = ProviderContainer(
    overrides: [
      homeStoreProvider.overrideWithValue(store),
      homeClockProvider.overrideWithValue(() => now),
    ],
  );

  /// Keeps [provider] alive like a page watching it, and returns its value
  /// once it has one.
  Future<T> load<T>(ProviderListenable<AsyncValue<T>> provider) async {
    final done = Completer<T>();
    final sub = container.listen<AsyncValue<T>>(provider, (_, next) {
      if (next.hasValue && !done.isCompleted) done.complete(next.value as T);
    }, fireImmediately: true);
    addTearDown(sub.close);
    return done.future;
  }

  setUp(() {
    store = FakeHomeStore()
      ..recent = FakeHomeStore.ids(1, 25)
      ..memories = FakeHomeStore.ids(100, 3)
      ..added = FakeHomeStore.ids(200, 4)
      ..albumKeys = ['a', 'b']
      ..artistKeys = ['x'];
    now = DateTime(2026, 12, 9, 12);
  });
  tearDown(() async {
    container.dispose();
    await store.close();
  });

  test('a shelf holds at most 20 rows, in the order of the ids', () async {
    open();
    final rows = await load(homeRecentProvider);
    expect(rows.length, 20);
    expect(
      [for (final r in rows) r.id.value],
      [for (var i = 1; i <= 20; i++) i],
    );
    expect(store.calls, ['recent 20', 'infos 20']);
  });

  test('the five shelves read what their store call gives', () async {
    open();
    expect((await load(homeMemoriesProvider)).length, 3);
    expect((await load(homeAddedProvider)).rows.length, 4);
    expect([for (final a in await load(homeAlbumsProvider)) a.key], ['a', 'b']);
    expect([for (final a in await load(homeArtistsProvider)) a.key], ['x']);
    expect(await load(homeHasTracksProvider), isTrue);
  });

  test('memories read the window of this day last year', () async {
    open();
    await load(homeMemoriesProvider);
    final w = memoriesWindow(now);
    expect(store.calls.first, 'memories ${w.start} ${w.end} 20');
  });

  group('refresh and errors', () {
    test('a bump reads again and shows the new rows', () async {
      open();
      final first = await load(homeRecentProvider);
      expect(first.first.id, const TrackId(1));
      store.recent = FakeHomeStore.ids(50, 2);
      store.plays.add(null);
      await pumpEventQueue();
      final now2 = container.read(homeRecentProvider).value!;
      expect([for (final r in now2) r.id.value], [50, 51]);
    });

    test('a failing read keeps the previous rows and asks once', () async {
      open();
      await load(homeRecentProvider);
      final before = store.calls.length;
      store.failWith = StateError('Secret title boom');
      store.plays.add(null);
      await pumpEventQueue();
      final state = container.read(homeRecentProvider);
      expect(state.hasError, isTrue);
      expect(state.value!.length, 20, reason: 'the old rows stay');
      // One read of ids, no retry of it.
      expect(store.calls.length - before, 1);
      await pumpEventQueue(times: 50);
      expect(store.calls.length - before, 1);
    });

    test('the log has the error type and no row text', () async {
      final lines = <String>[];
      Logger.root.level = Level.ALL;
      final sub = Logger.root.onRecord.listen((r) => lines.add(r.message));
      addTearDown(sub.cancel);
      open();
      await load(homeRecentProvider);
      store.failWith = StateError('Secret title boom');
      store.plays.add(null);
      await pumpEventQueue();
      expect(lines.where((l) => l.contains('StateError')), isNotEmpty);
      expect(lines.any((l) => l.contains('Secret')), isFalse);
    });
  });

  group('Mới thêm choice', () {
    test('default: the smallest preset holding the newest song', () async {
      store.newest = DateTime(2026, 12, 8).millisecondsSinceEpoch;
      open();
      final choice = await load(effectiveAddedChoiceProvider);
      expect(choice, const HomeAddedPreset(HomeAddedWindow.day3));
    });

    test('nothing in the library: all', () async {
      store.newest = null;
      open();
      expect(
        await load(effectiveAddedChoiceProvider),
        const HomeAddedPreset(HomeAddedWindow.all),
      );
    });

    test('the user choice wins and bounds the read', () async {
      store.newest = now.millisecondsSinceEpoch;
      open();
      final range = HomeAddedRange(
        DateTime(2026, 11, 1),
        DateTime(2026, 11, 3),
      );
      container.read(addedWindowChoiceProvider.notifier).choose(range);
      await load(homeAddedProvider);
      expect(
        store.calls.first,
        'added ${DateTime(2026, 11, 1).millisecondsSinceEpoch} '
        '${DateTime(2026, 11, 4).millisecondsSinceEpoch} 20',
      );
    });

    test('the choice outlives the readers; a preset keeps the last range', () {
      open();
      final range = HomeAddedRange(
        DateTime(2026, 11, 1),
        DateTime(2026, 11, 3),
      );
      final notifier = container.read(addedWindowChoiceProvider.notifier);
      notifier.choose(range);
      notifier.choose(const HomeAddedPreset(HomeAddedWindow.day7));
      final s = container.read(addedWindowChoiceProvider);
      expect(s.picked, const HomeAddedPreset(HomeAddedWindow.day7));
      expect(s.lastRange, range);
    });

    test('survives the auto-dispose of everything that reads it', () async {
      store.newest = now.millisecondsSinceEpoch;
      open();
      container
          .read(addedWindowChoiceProvider.notifier)
          .choose(const HomeAddedPreset(HomeAddedWindow.day30));
      final sub = container.listen(effectiveAddedChoiceProvider, (_, _) {});
      await pumpEventQueue();
      sub.close();
      await pumpEventQueue();
      expect(
        await load(effectiveAddedChoiceProvider),
        const HomeAddedPreset(HomeAddedWindow.day30),
      );
    });

    test('the default is never a custom range', () async {
      store.newest = DateTime(2020).millisecondsSinceEpoch;
      open();
      expect(
        await load(effectiveAddedChoiceProvider),
        const HomeAddedPreset(HomeAddedWindow.all),
      );
    });
  });

  testWidgets('continuous scan writes with slow reads still show a shelf', (
    tester,
  ) async {
    store.delay = const Duration(milliseconds: 600);
    open();
    container.listen(homeRecentProvider, (_, _) {});
    var shownAt = -1;
    for (var t = 0; t < 12000; t += 50) {
      store.tracks.add(null);
      await tester.pump(const Duration(milliseconds: 50));
      if (shownAt < 0 && container.read(homeRecentProvider).hasValue) {
        shownAt = t;
      }
    }
    expect(shownAt, inInclusiveRange(0, 3000));
    container.dispose();
    await tester.pump(const Duration(seconds: 40));
  });

  test('the added shelf names the choice its rows were read for', () async {
    store.newest = now.millisecondsSinceEpoch;
    open();
    final first = await load(homeAddedProvider);
    expect(first.choice, const HomeAddedPreset(HomeAddedWindow.day1));
    container
        .read(addedWindowChoiceProvider.notifier)
        .choose(const HomeAddedPreset(HomeAddedWindow.day30));
    await pumpEventQueue();
    store.failWith = StateError('x');
    container
        .read(addedWindowChoiceProvider.notifier)
        .choose(const HomeAddedPreset(HomeAddedWindow.day7));
    await pumpEventQueue(times: 30);
    final state = container.read(homeAddedProvider);
    // The failed read keeps old rows, and says which chip they belong to.
    expect(state.hasError, isTrue);
    expect(
      state.value!.choice,
      isNot(const HomeAddedPreset(HomeAddedWindow.day7)),
    );
  });
}
