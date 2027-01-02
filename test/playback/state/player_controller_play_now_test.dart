import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/queue_repository.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';

import '../support/controller_harness.dart';

void main() {
  late Harness h;
  setUp(() async => h = await Harness.create());
  tearDown(() => h.close());

  int entryAt(int i) => h.c.queueState.items[i].entryId;
  List<TrackId> order() => [for (final i in h.c.queueState.items) i.trackId];

  /// The queue of the first four tracks, so 4 and 5 are outside it.
  Future<void> playFour({int start = 1}) async {
    await h.c.playTracks(
      h.tracks.sublist(0, 4),
      startIndex: start,
      context: ctx,
    );
    await h.settle();
  }

  Future<void> expectReloads({bool shuffled = false}) async => expect(
    await QueueRepository(h.db).load(shuffled: shuffled),
    h.c.queueState.items,
  );

  test(
    'the new song takes the place and the keys of the replaced one',
    () async {
      await playFour();
      final old = h.c.queueState.items[1];
      await h.c.setRepeat(RepeatMode.all);
      await h.c.seek(const Duration(seconds: 42));

      await h.c.playNow(h.tracks[4], replacing: old.entryId);
      await h.settle();

      final t = h.tracks;
      expect(order(), [t[0], t[4], t[2], t[3]]);
      expect(h.c.queueState.current, 1);
      expect(h.c.queueState.currentItem!.sortKey, old.sortKey);
      expect(h.c.queueState.repeat, RepeatMode.all);
      expect(h.c.intent, PlayIntent.playing);
      expect(h.engine.lastStart, Duration.zero);
      await expectReloads();
    },
  );

  test('shuffled, then unshuffled: still the old place', () async {
    await playFour();
    await h.c.setShuffle(true);
    final old = h.c.queueState.currentItem!;
    final before = order();

    await h.c.playNow(h.tracks[4], replacing: old.entryId);
    await h.settle();

    expect(order(), [
      for (final t in before) t == old.trackId ? h.tracks[4] : t,
    ]);
    expect(h.c.queueState.currentItem!.shuffleKey, old.shuffleKey);
    await expectReloads(shuffled: true);
    await h.c.setShuffle(false);
    final t = h.tracks;
    expect(order(), [t[0], t[4], t[2], t[3]]);
    await expectReloads();
  });

  test('a waiting "play next" run keeps following the new song', () async {
    await playFour();
    await h.c.playNext([h.tracks[5]]);

    await h.c.playNow(h.tracks[4], replacing: entryAt(1));
    await h.settle();

    final t = h.tracks;
    expect(order(), [t[0], t[4], t[5], t[2], t[3]]);
    expect(h.c.queueState.playNextRun, 1);
  });

  test('an entry that left the queue: inserted before the run', () async {
    await playFour();
    final gone = entryAt(3);
    await h.c.playNext([h.tracks[5]]);
    await h.c.remove({gone});

    await h.c.playNow(h.tracks[4], replacing: gone);
    await h.settle();

    final t = h.tracks;
    expect(order(), [t[0], t[1], t[4], t[5], t[2]]);
    expect(h.c.queueState.current, 2);
    expect(h.c.queueState.playNextRun, 1);
    await expectReloads();
  });

  test('replacing an entry that is not playing moves to it', () async {
    await playFour();

    await h.c.playNow(h.tracks[4], replacing: entryAt(3));
    await h.settle();

    expect(h.c.queueState.current, 3);
    expect(h.c.queueState.currentItem!.trackId, h.tracks[4]);
    expect(h.c.queueState.length, 4);
  });

  test('an empty queue becomes a queue of that song', () async {
    await h.c.playNow(h.tracks[4]);
    await h.settle();

    expect(order(), [h.tracks[4]]);
    expect(h.c.intent, PlayIntent.playing);
  });
}
