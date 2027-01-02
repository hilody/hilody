import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';

import 'list_feeder_support.dart';

void main() {
  late FeedRig rig;
  setUp(() async => rig = await FeedRig.create(tracks: 10));
  tearDown(() => rig.close());

  /// A list whose second song is being looked up.
  Future<void> looking() async {
    rig.matcher.held.add(1);
    await rig.playAll(4);
    expect(rig.queue, [0]);
  }

  void answer() =>
      rig.matcher.lookups.first.answer(Matched(rig.matcher.tracks[1]));

  test('a cleared queue gets nothing and stays silent', () async {
    await looking();
    answer();
    await rig.sleep.h.c.clearQueue();
    await rig.settle();
    expect(rig.queue, isEmpty);
    expect(rig.sleep.h.c.intent, PlayIntent.stopped);
    expect(rig.looked, [0, 1]);
  });

  test('another list played meanwhile gets nothing', () async {
    await looking();
    final h = rig.sleep.h;
    final played = h.c.playTracks(
      [h.tracks[9]],
      startIndex: 0,
      context: const PlayContext(PlayContextKind.album),
    );
    answer();
    await played;
    await rig.settle();
    expect(rig.queue, [9]);
    expect(rig.looked, [0, 1]);
  });

  test('the same list again: only the new play appends', () async {
    await looking();
    await rig.playAll(4);
    answer();
    await rig.settle();
    expect(rig.queue, [0, 1, 2, 3]);
  });

  for (final paused in [false, true]) {
    test('Next past what is ready, ${paused ? 'paused' : 'playing'}: it stays '
        'so and the next song joins', () async {
      await looking();
      final h = rig.sleep.h;
      if (paused) await h.c.pause();
      final intent = h.c.intent;
      await rig.next();
      await rig.next();
      expect(rig.feeder.waiting, isTrue);
      answer();
      await rig.settle();
      expect(h.c.intent, intent);
      expect(h.c.queueState.current, 0);
      expect(rig.queue, [0, 1, 2, 3]);
    });
  }

  test('the queue runs out: the next song joins and waits', () async {
    await looking();
    await rig.sleep.end();
    expect(rig.sleep.h.c.intent, PlayIntent.paused);
    rig.sleep.h.engine.commands.clear();
    answer();
    await rig.settle();
    expect(rig.queue, [0, 1, 2, 3]);
    expect(rig.sleep.h.c.intent, PlayIntent.paused);
    expect(rig.sleep.h.engine.commands, isNot(contains('play')));
  });

  test('a song the user added stays, the list goes behind it', () async {
    await looking();
    await rig.sleep.h.c.enqueue([rig.sleep.h.tracks[9]]);
    answer();
    await rig.settle();
    expect(rig.queue, [0, 9, 1, 2]);
  });

  test('a sleep timer at the end of the queue holds the list', () async {
    await looking();
    rig.sleep.timer.startEndOfQueue();
    answer();
    await rig.settle();
    expect(rig.queue, [0]);
    expect(rig.feeder.waiting, isFalse);
    rig.sleep.timer.cancel();
    await rig.settle();
    expect(rig.queue, [0, 1, 2, 3]);
  });

  test('a sleep timer at the end of the track stops as set', () async {
    await looking();
    rig.sleep.timer.startEndOfTrack();
    answer();
    await rig.settle();
    await rig.sleep.end();
    expect(rig.sleep.h.c.intent, PlayIntent.paused);
    expect(rig.sleep.h.c.queueState.current, 1);
  });
}
