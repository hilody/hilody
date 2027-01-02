import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/match/list_feeder.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';

import 'list_feeder_support.dart';

void main() {
  late FeedRig rig;
  setUp(() async => rig = await FeedRig.create());
  tearDown(() => rig.close());

  Matcher skipped(int count, {bool choose = false}) => isA<FeedSkipped>()
      .having((n) => n.count, 'count', count)
      .having((n) => n.unsure, 'unsure', choose ? isNotNull : isNull);

  test('50 songs: four lookups, one more for each song heard', () async {
    expect(await rig.playAll(50), isA<MatchPlayed>());
    expect(rig.looked, [0, 1, 2, 3]);
    expect(rig.queue, [0, 1, 2, 3]);
    expect(rig.matcher.looked.skip(1).every((l) => l.background), isTrue);

    await rig.next();
    expect(rig.looked, [0, 1, 2, 3, 4]);
    expect(rig.queue, [0, 1, 2, 3, 4]);
  });

  test('a second list is fed too', () async {
    await rig.playAll(4);
    await rig.playAll(10, from: 4);
    expect(rig.queue, [4, 5, 6, 7]);
    await rig.next();
    expect(rig.queue, [4, 5, 6, 7, 8]);
  });

  test('songs with no version are skipped, told in one notice', () async {
    rig.matcher.scripted[1] = [unsure()];
    rig.matcher.scripted[2] = [const NotFound()];
    await rig.playAll(6);
    expect(rig.queue.take(2), [0, 3]);
    expect(rig.notices, [skipped(2)]);
  });

  test('a single unsure song offers a choice', () async {
    rig.matcher.scripted[1] = [unsure()];
    await rig.playAll(3);
    expect(rig.notices, [skipped(1, choose: true)]);
  });

  test('five in a row with no version end the list', () async {
    for (var i = 0; i < 10; i++) {
      rig.matcher.scripted[i] = [if (i.isEven) unsure() else const NotFound()];
    }
    await rig.playAll(10);
    expect(rig.looked, [0, 1, 2, 3, 4]);
    expect(rig.notices, [isA<FeedStopped>()]);
    expect(rig.queue, isEmpty);
  });

  test('a song that plays starts the count over', () async {
    for (final i in [1, 2, 3, 4, 6, 7, 8, 9]) {
      rig.matcher.scripted[i] = [const NotFound()];
    }
    await rig.playAll(11);
    expect(rig.queue, [0, 5, 10]);
    expect(rig.notices, [skipped(4), skipped(4)]);
  });

  test('shuffle is on, and repeat all keeps every appended song', () async {
    await rig.playAll(6, shuffle: true);
    expect(rig.sleep.h.c.queueState.shuffled, isTrue);
    await rig.sleep.h.c.setRepeat(RepeatMode.all);
    for (var i = 0; i < 8; i++) {
      await rig.next();
    }
    expect(rig.queue, [0, 1, 2, 3, 4, 5]);
  });

  test('after a restart the queue stays and nothing is looked up', () async {
    await rig.playAll(20);
    final looked = rig.looked.length;
    rig.sleep.disposeContainer();
    await rig.sleep.h.restart();
    await rig.sleep.h.settle();
    expect(rig.queue, [0, 1, 2, 3]);
    expect(rig.looked, hasLength(looked));
  });

  for (final (result, notice) in [
    (const Offline(), isA<FeedOffline>()),
    (const NoPlayer(), isA<FeedNoPlayer>()),
  ]) {
    test('${result.runtimeType} in the middle ends the list', () async {
      rig.matcher.scripted[2] = [result];
      await rig.playAll(6);
      expect(rig.looked, [0, 1, 2]);
      expect(rig.queue, [0, 1]);
      expect(rig.notices, [notice]);
    });
  }

  test('a rate limit waits and asks for the same song again', () async {
    rig.matcher.scripted[1] = [RateLimited(DateTime.now())];
    await rig.playAll(3);
    expect(rig.looked, [0, 1]);
    // reuse-ok: test-real-sleep: simulated-latency: the shortest rest is a real second
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    await rig.settle();
    expect(rig.looked, [0, 1, 1, 2]);
    expect(rig.queue, [0, 1, 2]);
    expect(rig.sleep.h.c.intent, PlayIntent.playing);
    expect(rig.notices, isEmpty);
  });

  test('a song a resting source may have is asked for again', () async {
    rig.matcher.scripted[1] = [
      NotFound(
        failed: {
          'yt': OnlineFailure(
            OnlineFailureKind.rateLimited,
            until: DateTime.now(),
          ),
        },
      ),
    ];
    await rig.playAll(3);
    expect(rig.looked, [0, 1]);
    // reuse-ok: test-real-sleep: simulated-latency: the shortest rest is a real second
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    await rig.settle();
    expect(rig.looked, [0, 1, 1, 2]);
    expect(rig.queue, [0, 1, 2]);
    expect(rig.notices, isEmpty);
  });

  test('a source that rests again is not waited for twice', () async {
    rig.matcher.scripted[1] = [
      for (var i = 0; i < 3; i++)
        NotFound(
          failed: {
            'yt': OnlineFailure(
              OnlineFailureKind.rateLimited,
              until: DateTime.now(),
            ),
          },
        ),
    ];
    await rig.playAll(3);
    // reuse-ok: test-real-sleep: simulated-latency: the shortest rest is a real second
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    await rig.settle();
    expect(rig.looked, [0, 1, 1, 2]);
    expect(rig.queue, [0, 2]);
    expect(rig.notices, [skipped(1)]);
  });
}
