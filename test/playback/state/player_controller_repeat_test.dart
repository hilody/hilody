import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/queue_logic.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/domain/sleep_stop_policy.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

class _StopAfterCurrent implements SleepStopPolicy {
  @override
  bool stopsAfterCurrent(QueueState queue) => true;

  @override
  void trackEnded() {}
}

void main() {
  late Harness h;
  setUp(() async => h = await Harness.create());
  tearDown(() => h.close());

  EngineToken handed() => h.engine.nexts.last!.token;
  int entryAt(int i) => h.c.queueState.items[i].entryId;
  Future<int> times() async => (await h.c.queueView.first).repeatTimes;
  Object? saved(String key) => h.settings.read(key);

  /// The engine starts the handed-over entry and reports it loaded.
  Future<void> advance() async {
    final t = handed();
    h.engine.emit(EngineAdvanced(t));
    h.engine.emit(EngineLoaded(t, const Duration(seconds: 10)));
    await h.settle();
  }

  /// The last entry of the pass ends with nothing handed over.
  Future<void> endLast() async {
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 10)));
    h.engine.emit(EngineEnded(h.loadedToken));
    await h.settle();
  }

  group('counted repeat', () {
    test('plays the entry N more times, then goes on', () async {
      await h.play();
      await h.settle();
      await h.c.setRepeatTimes(2);
      await h.settle();
      expect(await times(), 2);
      expect(saved('playback.repeat_count'), 2);
      expect(handed().entryId, entryAt(0), reason: 'the entry loops first');

      var last = handed();
      await advance();
      expect(await times(), 1);
      expect(h.c.queueState.current, 0);
      expect(handed().entryId, entryAt(0));
      expect(handed().handoff, greaterThan(last.handoff));

      last = handed();
      await advance();
      expect(await times(), 0);
      expect(saved('playback.repeat_count'), 0);
      expect(h.c.queueState.current, 0);
      expect(handed().entryId, entryAt(1), reason: 'the count is used up');
      expect(handed().handoff, greaterThan(last.handoff));

      await advance();
      expect(h.c.queueState.current, 1);
      expect(h.engine.loads, hasLength(1), reason: 'loops never reload');
    });

    test('keeps the repeat mode behind it: all wraps afterwards', () async {
      await h.c.setRepeat(RepeatMode.all);
      await h.play(start: 5);
      await h.settle();
      await h.c.setRepeatTimes(1);
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.all);
      await advance();
      expect(await times(), 0);
      expect(handed().entryId, entryAt(0), reason: 'wraps to the first');
      await advance();
      expect(h.c.queueState.current, 0);
    });

    test('over repeat one, the base becomes off', () async {
      await h.c.setRepeat(RepeatMode.one);
      await h.play();
      await h.settle();
      await h.c.setRepeatTimes(1);
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.off);
      expect(saved('playback.repeat'), 'off');
      await advance();
      expect(handed().entryId, entryAt(1), reason: 'one more play, then next');
    });

    test('stepping, the bounds and 0', () async {
      await h.play();
      await h.settle();
      await h.c.setRepeatTimes(5);
      expect(await times(), 5);
      await h.c.setRepeatTimes(6);
      expect(await times(), 6);
      await h.c.setRepeatTimes(500);
      expect(await times(), maxRepeatTimes);
      await h.c.setRepeatTimes(-3);
      expect(await times(), 0);
      expect(saved('playback.repeat_count'), 0);
      await h.settle();
      expect(handed().entryId, entryAt(1), reason: 'back to the next entry');
    });

    test('arming it hands the entry again in place of the next', () async {
      await h.play();
      await h.settle();
      expect(handed().entryId, entryAt(1));
      await h.c.setRepeatTimes(3);
      await h.settle();
      expect(handed().entryId, entryAt(0));
    });

    test('any change of the current entry ends it', () async {
      Future<void> arm({int start = 2}) async {
        await h.play(start: start);
        await h.settle();
        await h.c.setRepeatTimes(4);
        expect(await times(), 4);
      }

      await arm();
      await h.c.next();
      expect(await times(), 0, reason: 'next');

      await arm();
      await h.c.previous();
      expect(await times(), 0, reason: 'previous');

      await arm();
      await h.c.playEntry(entryAt(4));
      expect(await times(), 0, reason: 'a picked entry');

      await arm();
      await h.c.remove({entryAt(2)});
      expect(await times(), 0, reason: 'the entry was removed');

      await arm();
      await h.play(start: 1);
      expect(await times(), 0, reason: 'a new queue');

      await arm();
      await h.c.stop();
      expect(await times(), 0, reason: 'stop');
      expect(saved('playback.repeat_count'), 0);
    });

    test('pause, seek, shuffle and queue edits keep it', () async {
      await h.play(start: 1);
      await h.settle();
      await h.c.setRepeatTimes(3);
      await h.c.pause();
      await h.c.seek(const Duration(seconds: 5));
      await h.c.setShuffle(true);
      await h.c.enqueue([h.tracks[0]]);
      await h.c.move(entryAt(4), 3);
      expect(await times(), 3);
    });

    test('setting a repeat mode ends it, even the mode already set', () async {
      await h.play();
      await h.settle();
      await h.c.setRepeatTimes(3);
      await h.c.setRepeat(RepeatMode.off);
      expect(await times(), 0);
      await h.c.setRepeatTimes(3);
      await h.c.setRepeat(RepeatMode.all);
      expect(await times(), 0);
      expect(h.c.queueState.repeat, RepeatMode.all);
    });

    test('cannot be armed while stopped or after the queue ended', () async {
      await h.c.setRepeatTimes(2);
      expect(await times(), 0, reason: 'empty queue');

      await h.play(start: 5);
      await h.settle();
      await endLast();
      expect((await h.c.queueView.first).stopped, isTrue);
      await h.c.setRepeatTimes(2);
      expect(await times(), 0, reason: 'the queue ran out');

      await h.c.stop();
      await h.c.setRepeatTimes(2);
      expect(await times(), 0, reason: 'stopped');
      expect((await h.c.queueView.first).stopped, isTrue);

      await h.c.play();
      await h.settle();
      expect((await h.c.queueView.first).stopped, isFalse);
      await h.c.setRepeatTimes(2);
      expect(await times(), 2);
    });

    test('the end of the queue ends it', () async {
      await h.play(start: 5);
      await h.settle();
      await h.c.setRepeatTimes(1);
      await h.settle();
      final loop = handed();
      await advance();
      expect(await times(), 0);
      h.engine.emit(EngineEnded(loop));
      await h.settle();
      expect(h.c.intent, PlayIntent.paused);
      expect(h.notices.whereType<QueueEnd>(), hasLength(1));
    });

    test('a count and the mode survive a restart', () async {
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.play(start: 2);
      await h.settle();
      await h.c.setRepeatTimes(7);
      await h.restart();
      await h.settle();
      final v = await h.c.queueView.first;
      expect(v.repeat, RepeatMode.allShuffled);
      expect(v.repeatTimes, 7);
      expect(handed().entryId, entryAt(h.c.queueState.current!));
      await advance();
      expect(await times(), 6);
    });

    test('a bad or endless-one stored count is ignored', () async {
      await h.play();
      await h.settle();
      await h.settings.write('playback.repeat_count', 'many');
      await h.restart();
      await h.settle();
      expect(await times(), 0);

      await h.settings.write('playback.repeat_count', 12);
      await h.settings.write('playback.repeat', 'one');
      await h.restart();
      await h.settle();
      expect(await times(), 0, reason: 'a count never rides on endless one');

      await h.settings.write('playback.repeat', 'off');
      await h.settings.write('playback.repeat_count', 400);
      await h.restart();
      await h.settle();
      expect(await times(), maxRepeatTimes);
    });

    test(
      'non-gapless end with no hand-over reloads and uses one count',
      () async {
        await h.play();
        await h.settle();
        await h.c.setRepeatTimes(2);
        await h.settle();
        final loads = h.engine.loads.length;
        h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 10)));
        h.engine.emit(EngineEnded(h.loadedToken));
        await h.settle();

        expect(h.c.queueState.current, 0);
        expect(h.engine.loads, hasLength(loads + 1));
        expect(h.engine.loads.last.token.entryId, entryAt(0));
        expect(await times(), 1);
        expect(saved('playback.repeat_count'), 1);
      },
    );

    test(
      'an advance to an entry that does not follow reloads and uses one count',
      () async {
        await h.play();
        await h.settle();
        await h.c.setRepeatTimes(2);
        await h.settle();
        final loads = h.engine.loads.length;
        final stray = EngineToken(
          entryId: entryAt(2),
          generation: h.loadedToken.generation,
          handoff: 999,
        );
        h.engine.emit(EngineAdvanced(stray));
        await h.settle();

        expect(h.c.queueState.current, 0);
        expect(h.engine.loads, hasLength(loads + 1));
        expect(h.engine.loads.last.token.entryId, entryAt(0));
        expect(await times(), 1);
        expect(saved('playback.repeat_count'), 1);
      },
    );

    test('a sleep stop at a non-gapless end still drops the count', () async {
      await h.play();
      await h.settle();
      await h.c.setRepeatTimes(2);
      await h.c.setSleepStopPolicy(_StopAfterCurrent());
      await h.settle();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 10)));
      h.engine.emit(EngineEnded(h.loadedToken));
      await h.settle();

      expect(h.c.intent, PlayIntent.paused);
      expect(await times(), 0);
      expect(saved('playback.repeat_count'), 0);
    });

    test('advance to handed next in the same burst as setRepeatTimes drops the count and notifies once', () async {
      await h.play();
      await h.settle();
      final handedB = handed();
      expect(handedB.entryId, entryAt(1));

      final gate = Completer<void>();
      h.engine.seekGate = gate.future;
      final hold = h.c.seek(Duration.zero);
      final setCount = h.c.setRepeatTimes(2);
      h.engine.emit(EngineAdvanced(handedB));
      await pumpEventQueue();
      gate.complete();
      await hold;
      await setCount;
      await h.settle();

      expect(h.c.queueState.current, 1);
      expect(await times(), 0);
      expect(saved('playback.repeat_count'), 0);
      expect(handed().entryId, entryAt(2));

      final dropped = h.notices.whereType<RepeatCountDropped>().toList();
      expect(dropped, hasLength(1));
      expect(dropped.single.count, 2);

      await dropped.single.apply!();
      await h.settle();
      expect(await times(), 2);
      expect(saved('playback.repeat_count'), 2);
      expect(handed().entryId, entryAt(1));
    });

    test('undo back to the removed entry drops the count set on the replacement and notifies once', () async {
      await h.play();
      await h.settle();
      final entryA = entryAt(0);
      final token = await h.c.remove({entryA});
      await h.settle();
      await h.c.setRepeatTimes(3);
      await h.settle();
      expect(await times(), 3);

      await h.c.undo(token!);
      await h.settle();

      expect(h.c.queueState.currentItem?.entryId, entryA);
      expect(await times(), 0);
      expect(saved('playback.repeat_count'), 0);
      expect(handed().entryId, entryAt(1));

      final dropped = h.notices.whereType<RepeatCountDropped>().toList();
      expect(dropped, hasLength(1));
      expect(dropped.single.count, 3);

      await dropped.single.apply!();
      await h.settle();
      expect(await times(), 3);
      expect(saved('playback.repeat_count'), 3);
      expect(handed().entryId, entryA);
    });

    test(
      'Play on a restored unplayable entry stops on it and keeps the count',
      () async {
        await h.play();
        await h.settle();
        await h.c.setRepeatTimes(2);
        await h.settle();
        await h.markMissing(h.tracks[0]);
        await h.restart();
        await h.settle();
        expect(await times(), 2, reason: 'restored count stays while frozen');
        expect(h.notices.whereType<RepeatCountDropped>(), isEmpty);

        await h.c.play();
        await h.settle();

        expect(h.c.queueState.current, 0);
        expect(await times(), 2);
        expect(h.notices.whereType<StoppedAtFailure>(), hasLength(1));
        expect(h.notices.whereType<RepeatCountDropped>(), isEmpty);
      },
    );

    test('reconcile skipping an unplayable current entry drops its repeat count before picking next', () async {
      await h.play();
      await h.settle();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await h.settle();
      await h.c.setRepeatTimes(2);
      await h.settle();
      await h.markMissing(h.tracks[0]);
      h.engine.emit(EngineEnded(h.loadedToken));
      await h.settle();

      expect(h.c.queueState.current, 1);
      expect(await times(), 0);
      expect(saved('playback.repeat_count'), 0);
      expect(h.engine.nexts.last?.token.entryId, entryAt(2));
      expect(h.notices.whereType<TrackSkipped>(), hasLength(1));
      expect(h.notices.whereType<RepeatCountDropped>(), isEmpty);
    });

    test('user Next, Previous, pick and queue replace with a count notify once and apply works', () async {
      await h.play(start: 1);
      await h.settle();
      await h.c.setRepeatTimes(2);
      await h.settle();
      h.notices.clear();

      await h.c.next();
      await h.settle();
      expect(h.c.queueState.current, 2);
      expect(await times(), 0);
      expect(saved('playback.repeat_count'), 0);
      var dropped = h.notices.whereType<RepeatCountDropped>().toList();
      expect(dropped, hasLength(1), reason: 'next');
      expect(dropped.single.count, 2);
      await dropped.single.apply!();
      await h.settle();
      expect(await times(), 2);
      expect(handed().entryId, entryAt(2));

      h.notices.clear();
      await h.c.previous();
      await h.settle();
      expect(h.c.queueState.current, 1);
      expect(await times(), 0);
      dropped = h.notices.whereType<RepeatCountDropped>().toList();
      expect(dropped, hasLength(1), reason: 'previous');
      await dropped.single.apply!();
      await h.settle();
      expect(await times(), 2);

      h.notices.clear();
      await h.c.playEntry(entryAt(4));
      await h.settle();
      expect(h.c.queueState.current, 4);
      expect(await times(), 0);
      dropped = h.notices.whereType<RepeatCountDropped>().toList();
      expect(dropped, hasLength(1), reason: 'pick another row');
      await dropped.single.apply!();
      await h.settle();
      expect(await times(), 2);

      h.notices.clear();
      await h.play(start: 0);
      await h.settle();
      expect(await times(), 0);
      dropped = h.notices.whereType<RepeatCountDropped>().toList();
      expect(dropped, hasLength(1), reason: 'queue replace');
      await dropped.single.apply!();
      await h.settle();
      expect(await times(), 2);

      // Next at the end of a reshuffled pass changes the entry via _newPass.
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.play(start: 5);
      await h.settle();
      await h.c.setRepeatTimes(2);
      await h.settle();
      h.notices.clear();
      await h.c.next();
      await h.settle();
      expect(await times(), 0);
      expect(
        h.notices.whereType<RepeatCountDropped>(),
        hasLength(1),
        reason: 'next across reshuffled pass',
      );

      // Stop and clearQueue drop silently (no active entry left).
      await h.c.setRepeatTimes(2);
      await h.settle();
      h.notices.clear();
      await h.c.stop();
      await h.settle();
      expect(await times(), 0);
      expect(h.notices.whereType<RepeatCountDropped>(), isEmpty);

      await h.c.play();
      await h.settle();
      await h.c.setRepeatTimes(2);
      await h.settle();
      h.notices.clear();
      await h.c.clearQueue();
      await h.settle();
      expect(await times(), 0);
      expect(h.notices.whereType<RepeatCountDropped>(), isEmpty);
    });

    test('removing the current entry and undoing notify only when a count is dropped on an entry change', () async {
      await h.play();
      await h.settle();
      final entryA = entryAt(0);
      final entryB = entryAt(1);
      await h.c.setRepeatTimes(2);
      await h.settle();
      h.notices.clear();

      // Removing the current entry drops its count and notifies once.
      final removeCurrent = await h.c.remove({entryA});
      await h.settle();
      expect(h.c.queueState.currentItem?.entryId, entryB);
      expect(await times(), 0);
      expect(saved('playback.repeat_count'), 0);
      var dropped = h.notices.whereType<RepeatCountDropped>().toList();
      expect(dropped, hasLength(1));
      expect(dropped.single.count, 2);

      // Undo with no count set on the replacement emits no drop notice.
      h.notices.clear();
      await h.c.undo(removeCurrent!);
      await h.settle();
      expect(h.c.queueState.currentItem?.entryId, entryA);
      expect(await times(), 0);
      expect(h.notices.whereType<RepeatCountDropped>(), isEmpty);

      // Removing and undoing a non-current entry keeps the count quietly.
      await h.c.setRepeatTimes(3);
      await h.settle();
      h.notices.clear();
      final removeOther = await h.c.remove({entryB});
      await h.settle();
      expect(await times(), 3);
      expect(h.notices.whereType<RepeatCountDropped>(), isEmpty);
      await h.c.undo(removeOther!);
      await h.settle();
      expect(await times(), 3);
      expect(h.notices.whereType<RepeatCountDropped>(), isEmpty);

      // Removing current (notifies), applying count to replacement, then
      // undoing (notifies again) lets the user re-apply to the restored row.
      final removeAgain = await h.c.remove({entryA});
      await h.settle();
      dropped = h.notices.whereType<RepeatCountDropped>().toList();
      expect(dropped, hasLength(1));
      await dropped.single.apply!();
      await h.settle();
      expect(await times(), 3);

      h.notices.clear();
      await h.c.undo(removeAgain!);
      await h.settle();
      expect(h.c.queueState.currentItem?.entryId, entryA);
      expect(await times(), 0);
      dropped = h.notices.whereType<RepeatCountDropped>().toList();
      expect(dropped, hasLength(1));
      await dropped.single.apply!();
      await h.settle();
      expect(await times(), 3);
      expect(handed().entryId, entryA);
    });

    test('failure skip with a count emits TrackFailed only and drops the count without RepeatCountDropped', () async {
      await h.playUnasked();
      await h.settle();
      await h.c.setRepeatTimes(2);
      await h.settle();
      h.notices.clear();

      h.engine.emit(EngineFailed(h.loadedToken, 'bad file'));
      await h.settle();

      expect(h.c.queueState.current, 1);
      expect(await times(), 0);
      expect(saved('playback.repeat_count'), 0);
      expect(handed().entryId, entryAt(2));
      expect(h.notices.whereType<TrackFailed>(), hasLength(1));
      expect(h.notices.whereType<RepeatCountDropped>(), isEmpty);
    });

    test('cut-short remote advance with a count emits TrackFailed only and drops the count without RepeatCountDropped', () async {
      final port = FakeRemotePlayback();
      final rh = await Harness.create(tracks: 0, remoteTracks: 3, remote: port);
      addTearDown(rh.close);

      await rh.play();
      await rh.settle();
      rh.engine.emit(
        EngineLoaded(rh.loadedToken, const Duration(seconds: 200)),
      );
      await rh.settle();
      final handedNext = rh.engine.nexts.last!.token;
      expect(handedNext.entryId, rh.c.queueState.items[1].entryId);

      port.failures[rh.remoteUri(0)] = const RemoteFailure(
        RemoteFailureKind.track,
        installId: 'inst-1',
        sourceName: 'Zing',
      );

      final gate = Completer<void>();
      rh.engine.seekGate = gate.future;
      final hold = rh.c.seek(Duration.zero);
      final setCount = rh.c.setRepeatTimes(2);
      rh.engine.emit(EngineAdvanced(handedNext));
      await pumpEventQueue();
      gate.complete();
      await hold;
      await setCount;
      await rh.settle();

      expect(rh.c.queueState.current, 1);
      expect((await rh.c.queueView.first).repeatTimes, 0);
      expect(rh.settings.read('playback.repeat_count'), 0);
      expect(rh.notices.whereType<TrackFailed>(), hasLength(1));
      expect(rh.notices.whereType<RepeatCountDropped>(), isEmpty);
    });

    test('no dropped-repeat notice when the count runs out naturally or on a same-entry loop', () async {
      await h.play();
      await h.settle();
      await h.c.setRepeatTimes(2);
      await h.settle();

      await advance();
      expect(await times(), 1);
      expect(h.notices.whereType<RepeatCountDropped>(), isEmpty);

      await advance();
      expect(await times(), 0);
      expect(h.notices.whereType<RepeatCountDropped>(), isEmpty);

      await advance();
      expect(h.c.queueState.current, 1);
      expect(h.notices.whereType<RepeatCountDropped>(), isEmpty);
    });

    test(
      'dropped-repeat action does nothing once the current entry changed again',
      () async {
        await h.play();
        await h.settle();
        final token = await h.c.remove({entryAt(0)});
        await h.settle();
        await h.c.setRepeatTimes(3);
        await h.settle();
        await h.c.undo(token!);
        await h.settle();
        final dropped = h.notices.whereType<RepeatCountDropped>().single;

        await h.c.next();
        await h.settle();
        await dropped.apply!();
        await h.settle();
        expect(await times(), 0);
        expect(saved('playback.repeat_count'), 0);
      },
    );
  });

  group('repeat all, reshuffled every pass', () {
    test('the mode is saved with its own name', () async {
      await h.play();
      await h.settle();
      await h.c.setRepeat(RepeatMode.allShuffled);
      expect(saved('playback.repeat'), 'allShuffled');
      await h.restart();
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.allShuffled);
    });

    test('no next is handed on the last entry of a pass', () async {
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.play(start: 5);
      await h.settle();
      expect(h.engine.nexts.last, isNull);
      await h.c.playEntry(entryAt(0));
      await h.settle();
      expect(handed().entryId, entryAt(1), reason: 'inside a pass it follows');
    });

    test('each pass is a new order of the whole queue, never starting with '
        'the entry that just played', () async {
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.play(start: 5);
      await h.settle();
      final everyOrder = <String>{};
      for (var pass = 0; pass < 8; pass++) {
        final lastId = h.c.queueState.items.last.entryId;
        final loads = h.engine.loads.length;
        await endLast();
        final q = h.c.queueState;
        expect(q.shuffled, isTrue);
        expect(q.current, 0);
        expect([...h.order()]..sort(), [0, 1, 2, 3, 4, 5], reason: 'no loss');
        expect(q.items.first.entryId, isNot(lastId), reason: 'pass $pass');
        expect(h.engine.loads, hasLength(loads + 1));
        expect(h.engine.loads.last.token.entryId, q.items.first.entryId);
        expect(h.engine.lastLoadPlay, isTrue);
        everyOrder.add(h.order().join());
        // On to the last entry of the new pass.
        await h.c.playEntry(q.items.last.entryId);
        await h.settle();
      }
      expect(everyOrder.length, greaterThan(1));
      expect(saved('playback.shuffle'), true);
    });

    test('the new order is stored: a restart keeps it', () async {
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.play(start: 5);
      await h.settle();
      await endLast();
      final order = h.order();
      await h.restart();
      await h.settle();
      expect(h.order(), order);
      expect(h.c.queueState.shuffled, isTrue);
    });

    test('shuffle off still gives the order the user built', () async {
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.play(start: 5);
      await h.settle();
      await endLast();
      await h.c.setShuffle(false);
      expect(h.order(), [0, 1, 2, 3, 4, 5]);
      expect(h.c.queueState.repeat, RepeatMode.allShuffled);
    });

    test('Next on the last entry starts a new pass', () async {
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.play(start: 5);
      await h.settle();
      final lastId = entryAt(5);
      await h.c.next();
      await h.settle();
      expect(h.c.queueState.current, 0);
      expect(h.c.queueState.shuffled, isTrue);
      expect(h.c.queueState.items.first.entryId, isNot(lastId));
      expect(
        h.engine.loads.last.token.entryId,
        h.c.queueState.items.first.entryId,
      );
    });

    test('Next inside a pass does not reshuffle', () async {
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.play();
      await h.settle();
      await h.c.next();
      expect(h.order(), [0, 1, 2, 3, 4, 5]);
      expect(h.c.queueState.shuffled, isFalse);
    });

    test('a stale advance after a jump changes nothing', () async {
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.play(start: 4);
      await h.settle();
      final stale = handed();
      await h.c.playEntry(entryAt(5));
      await h.settle();
      h.engine.emit(EngineAdvanced(stale));
      await h.settle();
      expect(h.c.queueState.shuffled, isFalse, reason: 'stale: no change');
    });

    test(
      'an advance to a replaced next at the end of a pass starts the next pass',
      () async {
        await h.c.setRepeat(RepeatMode.allShuffled);
        await h.play(start: 4);
        await h.settle();
        final oldHanded = handed();
        final lastBefore = entryAt(4);
        await h.c.remove({entryAt(5)});
        await h.settle();
        expect(h.engine.nexts.last, isNull);
        final loads = h.engine.loads.length;

        h.engine.emit(EngineAdvanced(oldHanded));
        await h.settle();

        expect(h.c.queueState.shuffled, isTrue);
        expect(h.c.queueState.current, 0);
        expect(h.c.queueState.items.first.entryId, isNot(lastBefore));
        expect(h.engine.loads, hasLength(loads + 1));
        expect(
          h.engine.loads.last.token.entryId,
          h.c.queueState.items.first.entryId,
        );
      },
    );

    test('a one-entry queue plays the entry again', () async {
      final one = await Harness.create(tracks: 1);
      addTearDown(one.close);
      await one.c.setRepeat(RepeatMode.allShuffled);
      await one.play();
      await one.settle();
      one.engine.emit(
        EngineLoaded(one.loadedToken, const Duration(seconds: 9)),
      );
      one.engine.emit(EngineEnded(one.loadedToken));
      await one.settle();
      expect(one.engine.loads, hasLength(2));
      expect(one.engine.lastLoadPlay, isTrue);
      expect(one.c.intent, PlayIntent.playing);
    });

    test('with a count, the last entry loops before the new pass', () async {
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.play(start: 5);
      await h.settle();
      await h.c.setRepeatTimes(1);
      await h.settle();
      final loop = handed();
      expect(loop.entryId, entryAt(5), reason: 'loops, no new pass yet');
      final handOvers = h.engine.nexts.length;
      await advance();
      expect(h.c.queueState.current, 5);
      expect(h.engine.nexts, hasLength(handOvers), reason: 'count used up');
      h.engine.emit(EngineEnded(loop));
      await h.settle();
      expect(h.c.queueState.current, 0);
      expect(h.c.queueState.shuffled, isTrue, reason: 'the pass ended');
    });
  });

  group('manual Next and Previous keep the base mode', () {
    for (final (mode, nextAtLast) in [
      (RepeatMode.off, false),
      (RepeatMode.one, false),
      (RepeatMode.all, true),
    ]) {
      test(
        '$mode: Next on the last entry ${nextAtLast ? 'wraps' : 'stops'}',
        () async {
          await h.c.setRepeat(mode);
          await h.play(start: 5);
          await h.settle();
          await h.c.next();
          await h.settle();
          expect(h.c.queueState.current, nextAtLast ? 0 : 5);
          expect(h.c.queueState.repeat, mode);
        },
      );
    }

    test('repeat one: Next goes to the next entry', () async {
      await h.c.setRepeat(RepeatMode.one);
      await h.play(start: 1);
      await h.settle();
      await h.c.next();
      expect(h.c.queueState.current, 2);
      await h.c.previous();
      expect(h.c.queueState.current, 1);
    });
  });

  group('Previous at the first entry', () {
    test('repeat all goes to the last entry, quietly', () async {
      await h.c.setRepeat(RepeatMode.all);
      await h.play();
      await h.settle();
      final order = h.order();
      await h.c.previous();
      await h.settle();
      expect(h.c.queueState.current, 5);
      expect(h.notices, isEmpty);
      expect(h.order(), order);
    });

    test('repeat all shuffled restarts the entry and says so', () async {
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.play();
      await h.settle();
      final order = h.order();
      await h.c.previous();
      await h.settle();
      expect(h.c.queueState.current, 0);
      expect(h.notices.whereType<FirstTrack>(), hasLength(1));
      expect(h.engine.commands.last, startsWith('seek:0'));
      expect(h.order(), order, reason: 'no new pass');
    });

    for (final mode in [RepeatMode.off, RepeatMode.one]) {
      test('$mode restarts the entry and says so', () async {
        await h.c.setRepeat(mode);
        await h.play();
        await h.settle();
        await h.c.previous();
        await h.settle();
        expect(h.c.queueState.current, 0);
        expect(h.notices.whereType<FirstTrack>(), hasLength(1));
        expect(h.engine.commands.last, startsWith('seek:0'));
      });
    }

    test('a one-entry queue on repeat all plays again from 0', () async {
      final one = await Harness.create(tracks: 1);
      addTearDown(one.close);
      await one.c.setRepeat(RepeatMode.all);
      await one.play();
      await one.settle();
      final entry = one.c.queueState.currentItem!.entryId;
      await one.c.previous();
      await one.settle();
      expect(one.c.queueState.currentItem!.entryId, entry);
      expect(one.notices, isEmpty);
      expect(one.engine.lastStart, Duration.zero);
    });
  });

  group('repeat with an empty queue', () {
    test(
      'setting a repeat mode on an empty queue saves it without touching the '
      'engine and applies to the next queue opened',
      () async {
        await h.settle();
        expect(h.c.queueState.items, isEmpty);
        expect((await h.c.queueView.first).stopped, isTrue);

        for (final mode in [
          RepeatMode.one,
          RepeatMode.all,
          RepeatMode.allShuffled,
          RepeatMode.off,
          RepeatMode.one,
        ]) {
          await h.c.setRepeat(mode);
          await h.settle();
          final view = await h.c.queueView.first;
          expect(view.repeat, mode);
          expect(view.repeatTimes, 0);
          expect(view.stopped, isTrue);
        }
        expect(saved('playback.repeat'), 'one');
        expect(h.engineCreations, 0);

        await h.play();
        await h.settle();
        expect(h.c.queueState.repeat, RepeatMode.one);
        expect(handed().entryId, entryAt(0), reason: 'repeat one is active');
      },
    );

    test(
      'setRepeatTimes on an empty queue is a no-op and keeps repeat one',
      () async {
        await h.settle();
        await h.c.setRepeat(RepeatMode.one);
        await h.c.setRepeatTimes(4);
        await h.settle();
        expect(await times(), 0);
        expect(h.c.queueState.repeat, RepeatMode.one);
        expect(saved('playback.repeat'), 'one');
        expect(h.engineCreations, 0);
      },
    );

    test(
      'next and previous on an empty queue are safe in every repeat mode',
      () async {
        await h.settle();
        for (final mode in RepeatMode.values) {
          await h.c.setRepeat(mode);
          await h.c.next();
          await h.c.previous();
          await h.settle();
          expect(h.c.queueState.items, isEmpty);
          expect(h.notices, isEmpty);
          expect(h.engineCreations, 0);
        }
      },
    );

    test('removing the only entry drops a counted repeat, keeps the base mode '
        'and marks the view stopped', () async {
      final one = await Harness.create(tracks: 1);
      addTearDown(one.close);
      await one.c.setRepeat(RepeatMode.all);
      await one.play();
      await one.settle();
      await one.c.setRepeatTimes(3);
      await one.settle();
      expect((await one.c.queueView.first).repeatTimes, 3);

      final token = await one.c.remove({one.c.queueState.items.single.entryId});
      await one.settle();
      final emptied = await one.c.queueView.first;
      expect(emptied.length, 0);
      expect(emptied.repeat, RepeatMode.all);
      expect(emptied.repeatTimes, 0);
      expect(emptied.stopped, isTrue);
      expect(one.settings.read('playback.repeat_count'), 0);

      await one.c.undo(token!);
      await one.settle();
      final restored = await one.c.queueView.first;
      expect(restored.length, 1);
      expect(restored.repeat, RepeatMode.all);
      expect(restored.repeatTimes, 0);
    });

    test(
      'restoring an empty queue clears a leftover repeat count in settings',
      () async {
        final empty = await Harness.create(
          prepare: (h) async {
            await h.settings.write('playback.repeat', 'allShuffled');
            await h.settings.write('playback.repeat_count', 5);
          },
        );
        addTearDown(empty.close);
        await empty.settle();
        final view = await empty.c.queueView.first;
        expect(view.repeat, RepeatMode.allShuffled);
        expect(view.repeatTimes, 0);
        expect(view.stopped, isTrue);
        expect(empty.settings.read('playback.repeat_count'), 0);
      },
    );
  });
}
