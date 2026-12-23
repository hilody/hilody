import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/queue_logic.dart';
import 'package:hilody/src/playback/domain/queue_neighbours.dart';

import '../support/controller_harness.dart';
import '../support/queue_fixtures.dart';

/// 'none' | 'unknown' | the entry index of a known neighbour.
Object _show(Neighbour n, List<int> entryIds) => switch (n) {
  NoNeighbour() => 'none',
  UnknownNeighbour() => 'unknown',
  KnownNeighbour(:final item) => entryIds.indexOf(item.entryId),
};

void main() {
  group('table', () {
    // repeat, queue size, current, previous, next
    final cases = <(RepeatMode, int, int, Object, Object)>[
      (RepeatMode.off, 3, 0, 'none', 1),
      (RepeatMode.off, 3, 1, 0, 2),
      (RepeatMode.off, 3, 2, 1, 'none'),
      (RepeatMode.one, 3, 0, 'none', 1),
      (RepeatMode.one, 3, 1, 0, 2),
      (RepeatMode.one, 3, 2, 1, 'none'),
      (RepeatMode.all, 3, 0, 2, 1),
      (RepeatMode.all, 3, 1, 0, 2),
      (RepeatMode.all, 3, 2, 1, 0),
      (RepeatMode.allShuffled, 3, 0, 'none', 1),
      (RepeatMode.allShuffled, 3, 1, 0, 2),
      (RepeatMode.allShuffled, 3, 2, 1, 'unknown'),
      for (final r in RepeatMode.values) (r, 1, 0, 'none', 'none'),
    ];
    for (final (repeat, n, cur, prev, next) in cases) {
      test('$repeat, $n entries, at $cur', () {
        final s = makeQueue(n, current: cur, repeat: repeat);
        final ids = [for (final i in s.items) i.entryId];
        final nb = neighboursOf(s.items, cur, repeat);
        expect(_show(nb.previous, ids), prev, reason: 'previous');
        expect(_show(nb.next, ids), next, reason: 'next');
      });
    }

    test('an empty queue and nothing current have no neighbours', () {
      for (final repeat in RepeatMode.values) {
        final s = makeQueue(3, repeat: repeat);
        for (final nb in [
          neighboursOf(const [], null, repeat),
          neighboursOf(const [], 0, repeat),
          neighboursOf(s.items, null, repeat),
          neighboursOf(s.items, 7, repeat),
        ]) {
          expect(nb.previous, isA<NoNeighbour>());
          expect(nb.next, isA<NoNeighbour>());
        }
      }
    });
  });

  group('upNextOf', () {
    test('agrees with the automatic advance wherever that is known', () {
      for (final repeat in RepeatMode.values) {
        for (final times in [0, 2]) {
          for (final size in [1, 2, 3]) {
            for (var cur = 0; cur < size; cur++) {
              final s = makeQueue(size, current: cur, repeat: repeat);
              final auto = nextIndex(s, auto: true, loops: times);
              final got = upNextOf(s.items, cur, repeat, repeatTimes: times);
              final why = '$repeat, $times more, $size entries, at $cur';
              if (auto != null) {
                expect(got, KnownNeighbour(s.items[auto]), reason: why);
              } else if (repeat == RepeatMode.allShuffled && size == 1) {
                expect(got, KnownNeighbour(s.items[0]), reason: why);
              } else if (repeat == RepeatMode.allShuffled) {
                expect(got, isA<UnknownNeighbour>(), reason: why);
              } else {
                expect(got, isA<NoNeighbour>(), reason: why);
              }
            }
          }
        }
      }
    });

    // repeat, queue size, current, extra plays, up next
    final cases = <(RepeatMode, int, int, int, Object)>[
      (RepeatMode.off, 1, 0, 0, 'none'),
      (RepeatMode.all, 1, 0, 0, 0),
      (RepeatMode.one, 1, 0, 0, 0),
      (RepeatMode.allShuffled, 1, 0, 0, 0),
      (RepeatMode.off, 3, 2, 0, 'none'),
      (RepeatMode.all, 3, 2, 0, 0),
      (RepeatMode.one, 3, 2, 0, 2),
      (RepeatMode.allShuffled, 3, 2, 0, 'unknown'),
      (RepeatMode.off, 3, 2, 1, 2),
      (RepeatMode.allShuffled, 3, 2, 1, 2),
    ];
    for (final (repeat, n, cur, times, next) in cases) {
      test('$repeat, $n entries, at $cur, $times more', () {
        final s = makeQueue(n, current: cur, repeat: repeat);
        final ids = [for (final i in s.items) i.entryId];
        final got = upNextOf(s.items, cur, repeat, repeatTimes: times);
        expect(_show(got, ids), next);
      });
    }

    test('the same song twice is followed by its other entry', () {
      final first = makeQueue(2).items.first;
      final items = [first, first.withEntryId(9)];
      final got = upNextOf(items, 0, RepeatMode.off);
      expect((got as KnownNeighbour).item.entryId, 9);
    });

    test('a removal or a reorder changes what is up next', () {
      final s = makeQueue(3, current: 0);
      Neighbour of(QueueState q) => upNextOf(q.items, q.current, q.repeat);
      expect(of(s), KnownNeighbour(s.items[1]));
      final removed = remove(s, {s.items[1].entryId}).next;
      expect(of(removed), KnownNeighbour(s.items[2]));
      final moved = move(s, s.items[2].entryId, 1, KeyGen()).next;
      expect((of(moved) as KnownNeighbour).item.entryId, s.items[2].entryId);
    });

    test('nothing current has nothing up next', () {
      final s = makeQueue(3);
      for (final current in [null, -1, 7]) {
        expect(
          upNextOf(s.items, current, RepeatMode.one, repeatTimes: 1),
          isA<NoNeighbour>(),
        );
      }
    });
  });

  group('upcomingOf', () {
    List<int> at(
      int n,
      int cur,
      RepeatMode repeat, {
      int times = 0,
      int limit = 10,
    }) {
      final s = makeQueue(n, current: cur, repeat: repeat);
      final ids = [for (final i in s.items) i.entryId];
      return [
        for (final i in upcomingOf(
          s.items,
          cur,
          repeat,
          repeatTimes: times,
          limit: limit,
        ))
          ids.indexOf(i.entryId),
      ];
    }

    test('runs to the end, wraps one round, repeats and stops', () {
      expect(at(4, 1, RepeatMode.off), [2, 3]);
      expect(at(4, 3, RepeatMode.off), isEmpty);
      expect(at(3, 1, RepeatMode.all), [2, 0, 1]);
      expect(at(1, 0, RepeatMode.all), [0]);
      expect(at(3, 1, RepeatMode.one), [1]);
      expect(at(3, 0, RepeatMode.off, times: 2), [0, 0, 1, 2]);
      // The order of the next pass is not known.
      expect(at(3, 1, RepeatMode.allShuffled), [2]);
      expect(at(3, 2, RepeatMode.allShuffled), isEmpty);
      expect(at(1, 0, RepeatMode.allShuffled), [0]);
      expect(at(9, 0, RepeatMode.off, limit: 3), [1, 2, 3]);
      expect(at(3, 0, RepeatMode.off, times: 5, limit: 2), [0, 0]);
    });

    test('its first entry is the one up next', () {
      for (final repeat in RepeatMode.values) {
        for (final size in [1, 2, 3]) {
          for (var cur = 0; cur < size; cur++) {
            for (final times in [0, 1]) {
              final s = makeQueue(size, current: cur, repeat: repeat);
              final next = upNextOf(s.items, cur, repeat, repeatTimes: times);
              final list = upcomingOf(
                s.items,
                cur,
                repeat,
                repeatTimes: times,
                limit: 4,
              );
              expect(
                list.firstOrNull,
                next is KnownNeighbour ? next.item : null,
                reason: '$repeat, $size at $cur, $times',
              );
            }
          }
        }
      }
    });

    test('a removed entry leaves the list, the same song twice stays', () {
      final s = makeQueue(4, current: 0);
      final removed = remove(s, {s.items[2].entryId}).next;
      expect(upcomingOf(removed.items, 0, RepeatMode.off, limit: 9), [
        s.items[1],
        s.items[3],
      ]);
      final twice = enqueue(s, [s.items[1].trackId], KeyGen()).next;
      expect(
        upcomingOf(
          twice.items,
          0,
          RepeatMode.off,
          limit: 9,
        ).map((i) => i.trackId),
        [
          s.items[1].trackId,
          s.items[2].trackId,
          s.items[3].trackId,
          s.items[1].trackId,
        ],
      );
    });

    test('nothing current has nothing coming', () {
      final s = makeQueue(3);
      expect(upcomingOf(s.items, null, RepeatMode.all, limit: 3), isEmpty);
      expect(upcomingOf(s.items, 7, RepeatMode.one, limit: 3), isEmpty);
    });
  });

  group('agrees with the controller', () {
    for (final repeat in RepeatMode.values) {
      for (final size in [1, 2, 3]) {
        for (var cur = 0; cur < size; cur++) {
          test('$repeat, $size entries, at $cur: Next', () async {
            final h = await Harness.create(tracks: size);
            addTearDown(h.close);
            await h.c.setRepeat(repeat);
            await h.play(start: cur);
            await h.settle();
            final entryIds = [for (final i in h.c.queueState.items) i.entryId];
            final before = h.c.queueState.currentItem!.entryId;
            final nb = neighboursOf(
              h.c.queueState.items,
              h.c.queueState.current,
              repeat,
            );
            await h.c.next();
            await h.settle();
            final after = h.c.queueState.currentItem!.entryId;
            switch (nb.next) {
              case KnownNeighbour(:final item):
                expect(after, item.entryId);
              case NoNeighbour():
                expect(after, before, reason: 'Next stays on the entry');
              case UnknownNeighbour():
                // A new pass: the first entry of a new order.
                expect(h.c.queueState.current, 0);
            }
            expect(entryIds, isNotEmpty);
          });

          test('$repeat, $size entries, at $cur: Previous', () async {
            final h = await Harness.create(tracks: size);
            addTearDown(h.close);
            await h.c.setRepeat(repeat);
            await h.play(start: cur);
            await h.settle();
            final before = h.c.queueState.currentItem!.entryId;
            final nb = neighboursOf(
              h.c.queueState.items,
              h.c.queueState.current,
              repeat,
            );
            await h.c.previous();
            await h.settle();
            final after = h.c.queueState.currentItem!.entryId;
            switch (nb.previous) {
              case KnownNeighbour(:final item):
                expect(after, item.entryId);
              case NoNeighbour():
                expect(after, before, reason: 'Previous restarts the entry');
              case UnknownNeighbour():
                fail('Previous is never unknown');
            }
          });
        }
      }
    }
  });
}
