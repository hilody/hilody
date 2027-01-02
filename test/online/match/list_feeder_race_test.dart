import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/play/play_requests.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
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

  void answer([int song = 1]) =>
      rig.matcher.lookups.first.answer(Matched(rig.matcher.tracks[song]));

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
    await played;
    await rig.settle();
    // The lookup of the old list is cancelled, not only ignored.
    expect(rig.matcher.lookups.first.cancelled, isTrue);
    answer();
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

  /// ▶ on a second list while the first one plays, its first song still being
  /// looked up.
  Future<({Future<MatchOutcome> outcome})> pressed() async {
    await rig.playAll(3);
    rig.matcher.held.add(4);
    final outcome = rig.feeder.playAll([song(4)], sourceName: 'Apple Music');
    await rig.settle();
    return (outcome: outcome);
  }

  final meanwhile = <String, Future<void> Function()>{
    'Pause': () => rig.sleep.h.c.pause(),
    'the play button': () => rig.sleep.h.c.playPause(),
    'Stop': () => rig.sleep.h.c.stop(),
    // A play that takes no play request, as an AI tool's or a restore.
    'another queue': () => rig.sleep.h.c.playTracks(
      [rig.sleep.h.tracks[9]],
      startIndex: 0,
      context: PlayContext(PlayContextKind.album, label: 'A'.toString()),
    ),
  };
  for (final e in meanwhile.entries) {
    test(
      '${e.key} while the first song is looked up: it does not play',
      () async {
        final press = await pressed();
        await e.value();
        await rig.settle();
        final queue = rig.queue;
        final intent = rig.sleep.h.c.intent;
        answer(4);
        expect(await press.outcome, isA<MatchIgnored>());
        await rig.settle();
        expect(rig.queue, queue);
        expect(rig.sleep.h.c.intent, intent);
      },
    );
  }

  test('a pause while the first song is looked up ends the search', () async {
    await rig.playAll(3);
    rig.matcher.held.add(4);
    final outcome = rig.feeder.playAll([
      song(4),
      song(5),
    ], sourceName: 'Apple Music');
    await rig.settle();
    await rig.sleep.h.c.pause();
    await rig.settle();
    final looked = [...rig.looked];
    rig.matcher.lookups.first.answer(const NotFound());
    expect(await outcome, isA<MatchIgnored>());
    await rig.settle();
    expect(rig.looked, looked);
  });

  test('a pause while the first song starts keeps the list coming', () async {
    rig.matcher.held.add(0);
    final outcome = rig.feeder.playAll([
      for (var i = 0; i < 4; i++) song(i),
    ], sourceName: 'Apple Music');
    await rig.settle();
    answer(0);
    // Written right before the player is asked to play.
    final starting = rig.sleep.container.read(startedSongsProvider);
    for (var i = 0; i < 100 && starting.isEmpty; i++) {
      await Future<void>.microtask(() {});
    }
    expect(starting, isNotEmpty);
    expect(rig.queue, isEmpty);
    await rig.sleep.h.c.pause();
    expect(await outcome, isA<MatchPlayed>());
    await rig.settle();
    expect(rig.sleep.h.c.intent, PlayIntent.paused);
    expect(rig.queue, [0, 1, 2, 3]);
  });

  test('▶ then another play while the first song is looked up', () async {
    final press = await pressed();
    rig.sleep.container.read(playRequestsProvider.notifier).begin();
    await rig.settle();
    expect(rig.matcher.lookups.first.cancelled, isTrue);
    answer(4);
    expect(await press.outcome, isA<MatchIgnored>());
    expect(rig.queue, [0, 1, 2]);
  });

  test('a rate limit before the first song ends the press at once', () async {
    rig.matcher.scripted[0] = [
      RateLimited(DateTime.now().add(const Duration(minutes: 1))),
    ];
    expect(await rig.playAll(3), isA<MatchError>());
    expect(rig.looked, [0]);
    expect(rig.queue, isEmpty);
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

  test(
    'a sleep timer by songs stops as set and the list stays still',
    () async {
      await looking();
      rig.sleep.timer.startTracks(1);
      answer();
      await rig.settle();
      rig.sleep.h.engine.commands.clear();
      await rig.sleep.end();
      await rig.settle();
      expect(rig.sleep.h.c.intent, PlayIntent.paused);
      expect(rig.sleep.h.c.queueState.current, 1);
      expect(rig.sleep.h.engine.commands, isNot(contains('play')));
    },
  );

  test(
    'a sleep timer by minutes: appending leaves the fade and the stop',
    () async {
      await looking();
      final engine = rig.sleep.h.engine;
      engine.emit(
        EngineLoaded(rig.sleep.h.loadedToken, const Duration(minutes: 3)),
      );
      await rig.settle();
      rig.sleep.timer.startMinutes(1);
      await rig.sleep.pass(const Duration(seconds: 55));
      rig.sleep.h.engine.commands.clear();
      answer();
      await rig.settle();
      expect(rig.queue, [0, 1, 2, 3]);
      expect(rig.sleep.volumes(), isNot(contains(100)));
      await rig.sleep.pass(const Duration(seconds: 5));
      await rig.settle();
      expect(rig.sleep.h.c.intent, PlayIntent.paused);
      expect(rig.sleep.h.c.queueState.current, 0);
    },
  );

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
