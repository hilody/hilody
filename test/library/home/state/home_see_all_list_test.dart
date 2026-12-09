import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/home/home_limits.dart';
import 'package:kanaru/src/library/domain/home/home_windows.dart';
import 'package:kanaru/src/library/state/home/home_see_all_list.dart';
import 'package:kanaru/src/library/state/home/home_store_provider.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';

import '../../../support/async_settle.dart';
import 'fake_home_store.dart';

void main() {
  late FakeHomeStore store;
  late ProviderContainer container;
  final now = DateTime(2026, 12, 9, 12);

  setUp(() {
    store = FakeHomeStore();
    container = ProviderContainer(
      overrides: [
        homeStoreProvider.overrideWithValue(store),
        homeClockProvider.overrideWithValue(() => now),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await store.close();
  });

  final choice = const HomeAddedPreset(HomeAddedWindow.all);

  HomeSeeAllState<TrackId, TrackInfo> read() =>
      container.read(homeSeeAllAddedProvider(choice));

  /// Opens the list and waits until its first read is over.
  Future<void> open() async {
    final sub = container.listen(homeSeeAllAddedProvider(choice), (_, _) {});
    addTearDown(sub.close);
    await until(() => !read().loading);
  }

  test('starts loading, then holds the count and the first page', () async {
    store.added = FakeHomeStore.ids(1, 130);
    final sub = container.listen(homeSeeAllAddedProvider(choice), (_, _) {});
    addTearDown(sub.close);
    expect(read().loading, isTrue);
    expect(read().keys, isEmpty);
    await until(() => !read().loading);
    // The id list is capped at 100 by the read, the rows come 50 at a time.
    expect(store.calls.first, endsWith(' $homeSeeAllCap'));
    store.added = store.added.take(homeSeeAllCap).toList();
    expect(read().keys.length, 100);
    expect(read().rows.length, homeSeeAllPage);
    expect(read().hasMore, isTrue);
    expect(store.calls.where((c) => c.startsWith('infos')), ['infos 50']);
  });

  test('the count is exactly min(count, 100): a short list is short', () async {
    store.added = FakeHomeStore.ids(1, 7);
    await open();
    expect(read().keys.length, 7);
    expect(read().rows.length, 7);
    expect(read().hasMore, isFalse);
  });

  test('an empty list is empty, not loading', () async {
    await open();
    expect(read().keys, isEmpty);
    expect(read().loading, isFalse);
    expect(read().failed, isFalse);
  });

  test('loadNext reads the second page; a third read never happens', () async {
    store.added = FakeHomeStore.ids(1, homeSeeAllCap);
    await open();
    await container.read(homeSeeAllAddedProvider(choice).notifier).loadNext();
    expect(read().rows.length, 100);
    expect(read().hasMore, isFalse);
    final calls = store.calls.length;
    await container.read(homeSeeAllAddedProvider(choice).notifier).loadNext();
    expect(store.calls.length, calls);
    expect(store.calls.where((c) => c.startsWith('infos')).length, 2);
  });

  test('loadNext while a read runs does nothing', () async {
    store.added = FakeHomeStore.ids(1, 100);
    await open();
    final gate = store.hold = Completer<void>();
    final notifier = container.read(homeSeeAllAddedProvider(choice).notifier);
    final first = notifier.loadNext();
    final second = notifier.loadNext();
    gate.complete();
    await first;
    await second;
    expect(store.calls.where((c) => c.startsWith('infos')).length, 2);
    expect(read().rows.length, 100);
  });

  test(
    'a failed page shows failed, keeps the rows, retry asks again',
    () async {
      store.added = FakeHomeStore.ids(1, 100);
      await open();
      final notifier = container.read(homeSeeAllAddedProvider(choice).notifier);
      store.failWith = StateError('Secret title boom');
      await notifier.loadNext();
      expect(read().failed, isTrue);
      expect(read().loading, isFalse);
      expect(read().rows.length, homeSeeAllPage);
      // While failed, scrolling does not hammer the store.
      final calls = store.calls.length;
      await notifier.loadNext();
      expect(store.calls.length, calls);
      store.failWith = null;
      await notifier.retry();
      expect(read().failed, isFalse);
      expect(read().rows.length, 100);
    },
  );

  test('a failed first read can be retried', () async {
    store.added = FakeHomeStore.ids(1, 10);
    store.failWith = StateError('x');
    await open();
    expect(read().failed, isTrue);
    expect(read().keys, isEmpty);
    store.failWith = null;
    await container.read(homeSeeAllAddedProvider(choice).notifier).retry();
    expect(read().rows.length, 10);
    expect(read().failed, isFalse);
  });

  test(
    'a refresh re-reads the ids and the loaded pages and swaps them',
    () async {
      store.added = FakeHomeStore.ids(1, 100);
      await open();
      await container.read(homeSeeAllAddedProvider(choice).notifier).loadNext();
      expect(read().rows.length, 100);
      // New songs arrive in front; both pages are read again.
      store.added = FakeHomeStore.ids(1000, 100);
      final before = store.calls.length;
      store.plays.add(null);
      await until(() => read().rows.first.id.value == 1000);
      expect(read().rows.length, 100);
      expect(read().keys.first, const TrackId(1000));
      expect(store.calls.skip(before).where((c) => c.startsWith('infos')), [
        'infos 100',
      ]);
    },
  );

  test('the old rows stay while a refresh is reading', () async {
    store.added = FakeHomeStore.ids(1, 10);
    await open();
    final gate = store.hold = Completer<void>();
    store.added = FakeHomeStore.ids(500, 10);
    store.plays.add(null);
    await pumpEventQueue();
    expect(read().rows.first.id.value, 1);
    gate.complete();
    await until(() => read().rows.first.id.value == 500);
  });

  test('a failed refresh keeps what is shown', () async {
    store.added = FakeHomeStore.ids(1, 10);
    await open();
    store.failWith = StateError('x');
    store.plays.add(null);
    await pumpEventQueue(times: 20);
    expect(read().rows.length, 10);
    expect(read().failed, isFalse);
  });

  test(
    'a page asked for while a play lands: both pages of the new list',
    () async {
      store.added = FakeHomeStore.ids(1, 100);
      await open();
      final gate = store.hold = Completer<void>();
      final notifier = container.read(homeSeeAllAddedProvider(choice).notifier);
      final page = notifier.loadNext();
      await pumpEventQueue();
      store.added = FakeHomeStore.ids(700, 100);
      store.plays.add(null);
      gate.complete();
      store.hold = null;
      await page;
      await until(
        () => read().keys.first.value == 700 && read().rows.length == 100,
      );
      expect(read().rows.map((r) => r.id.value).toSet().length, 100);
      expect(read().hasMore, isFalse);
    },
  );

  group('one owner: asking for a page while a refresh reads', () {
    /// 100 songs, 50 shown; a play lands and the refresh waits on a gate.
    Future<Completer<void>> refreshing() async {
      store.added = FakeHomeStore.ids(1, 100);
      await open();
      final gate = store.hold = Completer<void>();
      store.plays.add(null);
      await pumpEventQueue();
      return gate;
    }

    test('the refresh ends first: no key twice, none lost', () async {
      final gate = await refreshing();
      // Song 70 moves to the front while the user scrolls.
      store.added = [
        const TrackId(70),
        ...FakeHomeStore.ids(1, 100).where((i) => i.value != 70),
      ];
      final next = container
          .read(homeSeeAllAddedProvider(choice).notifier)
          .loadNext();
      gate.complete();
      store.hold = null;
      await next;
      await until(() => read().rows.length == 100 && !read().loading);
      final keys = read().keys.map((k) => k.value).toList();
      expect(keys.toSet().length, 100);
      expect(keys.first, 70);
      expect(read().rows.map((r) => r.id.value).toList(), keys);
      expect(read().failed, isFalse);
    });

    test('the list shrinks meanwhile: no error, the shorter list', () async {
      final gate = await refreshing();
      store.added = FakeHomeStore.ids(1, 10);
      final next = container
          .read(homeSeeAllAddedProvider(choice).notifier)
          .loadNext();
      gate.complete();
      store.hold = null;
      await next;
      await until(() => read().keys.length == 10 && !read().loading);
      expect(read().failed, isFalse);
      expect(read().rows.length, 10);
    });

    test('the page lands first: the refresh keeps all rows shown', () async {
      store.added = FakeHomeStore.ids(1, 100);
      await open();
      final gate = store.hold = Completer<void>();
      final next = container
          .read(homeSeeAllAddedProvider(choice).notifier)
          .loadNext();
      await pumpEventQueue();
      store.plays.add(null);
      gate.complete();
      store.hold = null;
      await next;
      await until(() => read().rows.length == 100 && !read().loading);
      await pumpEventQueue(times: 30);
      expect(read().rows.length, 100);
      expect(read().keys.length, 100);
    });
  });

  test('an empty list does not blink while it is read again', () async {
    await open();
    final seen = <bool>[];
    container.listen(
      homeSeeAllAddedProvider(choice),
      (_, n) => seen.add(n.loading),
    );
    store.plays.add(null);
    await pumpEventQueue(times: 30);
    expect(seen.where((l) => l), isEmpty);
    expect(read().loading, isFalse);
  });

  test('a failed refresh of an empty list keeps the empty page', () async {
    await open();
    store.failWith = StateError('x');
    store.plays.add(null);
    await pumpEventQueue(times: 30);
    expect(read().failed, isFalse);
    expect(read().loading, isFalse);
  });

  testWidgets('continuous scan writes with slow reads still show rows', (
    tester,
  ) async {
    store.added = FakeHomeStore.ids(1, 100);
    store.delay = const Duration(milliseconds: 600);
    container.listen(homeSeeAllAddedProvider(choice), (_, _) {});
    var shownAt = -1;
    for (var t = 0; t < 12000; t += 50) {
      store.tracks.add(null);
      await tester.pump(const Duration(milliseconds: 50));
      if (shownAt < 0 && read().rows.isNotEmpty) shownAt = t;
    }
    expect(shownAt, inInclusiveRange(0, 3000));
    container.dispose();
    await tester.pump(const Duration(seconds: 40));
  });

  test('a row gone between the reads is dropped from rows and keys', () async {
    store.added = FakeHomeStore.ids(1, 100);
    store.goneTracks = {3, 4};
    await open();
    expect(read().rows.length, homeSeeAllPage - 2);
    expect(read().keys.length, 98);
    expect(read().keys.contains(const TrackId(3)), isFalse);
    expect(read().hasMore, isTrue);
    store.goneTracks = {60};
    await container.read(homeSeeAllAddedProvider(choice).notifier).loadNext();
    expect(read().rows.length, 97);
    expect(read().keys.length, 97);
    expect(read().hasMore, isFalse);
  });

  group('the other three lists', () {
    test('memories are capped and paged like the added list', () async {
      store.memories = FakeHomeStore.ids(1, 120);
      final sub = container.listen(homeSeeAllMemoriesProvider, (_, _) {});
      addTearDown(sub.close);
      await until(() => !container.read(homeSeeAllMemoriesProvider).loading);
      expect(
        store.calls.first,
        endsWith(' $homeSeeAllCap'),
        reason: 'the read asks for the cap, not for more',
      );
      expect(container.read(homeSeeAllMemoriesProvider).rows.length, 50);
    });

    test('albums and artists read keys, then cards', () async {
      store.albumKeys = [for (var i = 0; i < 60; i++) 'al$i'];
      store.artistKeys = ['ar1', 'ar2'];
      final a = container.listen(homeSeeAllAlbumsProvider, (_, _) {});
      final b = container.listen(homeSeeAllArtistsProvider, (_, _) {});
      addTearDown(a.close);
      addTearDown(b.close);
      await until(
        () =>
            !container.read(homeSeeAllAlbumsProvider).loading &&
            !container.read(homeSeeAllArtistsProvider).loading,
      );
      final albums = container.read(homeSeeAllAlbumsProvider);
      expect(albums.keys.length, 60);
      expect(albums.rows.length, 50);
      expect(container.read(homeSeeAllArtistsProvider).rows.length, 2);
    });
  });

  group('a failed list', () {
    test('a refresh repairs a failed second page', () async {
      store.added = FakeHomeStore.ids(1, 100);
      await open();
      final notifier = container.read(homeSeeAllAddedProvider(choice).notifier);
      store.failWith = StateError('x');
      await notifier.loadNext();
      expect(read().failed, isTrue);
      store.failWith = null;
      store.added = FakeHomeStore.ids(500, 100);
      store.plays.add(null);
      await until(() => read().keys.first.value == 500 && !read().failed);
      expect(read().rows.first.id.value, 500);
    });

    test('a refresh repairs a failed first read', () async {
      store.added = FakeHomeStore.ids(1, 10);
      store.failWith = StateError('x');
      await open();
      expect(read().failed, isTrue);
      store.failWith = null;
      store.plays.add(null);
      await until(() => read().rows.length == 10);
      expect(read().failed, isFalse);
    });

    test('another failure leaves it failed, with its rows', () async {
      store.added = FakeHomeStore.ids(1, 100);
      await open();
      final notifier = container.read(homeSeeAllAddedProvider(choice).notifier);
      store.failWith = StateError('x');
      await notifier.loadNext();
      store.plays.add(null);
      await pumpEventQueue(times: 30);
      expect(read().failed, isTrue);
      expect(read().rows.length, homeSeeAllPage);
    });
  });

  test('a listener that asks for more when the list arrives is served', () async {
    // 51 keys, two of whose rows vanish between the two reads: 48 rows, one
    // key left. A scroll listener asks for the next page as soon as it sees it.
    store.added = FakeHomeStore.ids(1, 51);
    store.goneTracks = {3, 4};
    container.listen(homeSeeAllAddedProvider(choice), (_, next) {
      if (next.ready && next.hasMore && !next.loading) {
        unawaited(
          container.read(homeSeeAllAddedProvider(choice).notifier).loadNext(),
        );
      }
    }, fireImmediately: true);
    await until(() => read().ready && !read().loading);
    await until(() => read().loaded == read().keys.length);
    expect(read().rows.length, 49);
    expect(read().hasMore, isFalse);
  });

  testWidgets('a read that never ends does not hold an open page', (
    tester,
  ) async {
    store.added = FakeHomeStore.ids(1, 10);
    container.listen(homeSeeAllAddedProvider(choice), (_, _) {});
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
    expect(read().rows.length, 10);
    // The next refresh hangs for good.
    final stuck = store.hold = Completer<void>();
    store.plays.add(null);
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 1));
    expect(read().rows.length, 10, reason: 'the old rows stay');
    // The store answers again; the next bump reads again.
    store.hold = null;
    store.added = FakeHomeStore.ids(900, 10);
    store.plays.add(null);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
    expect(read().rows.first.id.value, 900);
    stuck.complete();
    container.dispose();
    await tester.pump(const Duration(seconds: 40));
  });
}
