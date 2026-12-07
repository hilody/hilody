import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/domain/queue_logic.dart';

import '../support/controller_harness.dart';

void main() {
  late Harness h;
  setUp(() async => h = await Harness.create());
  tearDown(() => h.close());

  Object? saved(String key) => h.settings.read(key);
  Future<int> times() async => (await h.c.queueView.first).repeatTimes;
  List<RepeatCycled> cycles() => h.notices.whereType<RepeatCycled>().toList();

  Future<void> cycle() async {
    await h.c.cycleRepeat();
    await h.settle();
  }

  group('one step', () {
    for (final (from, to) in [
      (RepeatMode.off, RepeatMode.all),
      (RepeatMode.all, RepeatMode.one),
      (RepeatMode.one, RepeatMode.off),
      (RepeatMode.allShuffled, RepeatMode.off),
    ]) {
      test('${from.name} goes to ${to.name}', () async {
        await h.c.setRepeat(from);
        await h.play();
        await h.settle();
        await cycle();
        expect(h.c.queueState.repeat, to);
        expect(saved('playback.repeat'), to.name);
        expect(cycles().single.mode, to);
      });
    }

    test('a counted repeat goes to off, whatever its base', () async {
      await h.c.setRepeat(RepeatMode.all);
      await h.play();
      await h.settle();
      await h.c.setRepeatTimes(3);
      await h.settle();
      await cycle();
      expect(h.c.queueState.repeat, RepeatMode.off);
      expect(await times(), 0);
      expect(saved('playback.repeat_count'), 0);
    });

    test('does nothing on an empty queue', () async {
      await cycle();
      expect(h.c.queueState.repeat, RepeatMode.off);
      expect(cycles(), isEmpty);
    });

    test('three quick calls make three steps', () async {
      await h.play();
      await h.settle();
      final all = [h.c.cycleRepeat(), h.c.cycleRepeat(), h.c.cycleRepeat()];
      await Future.wait(all);
      await h.settle();
      expect(cycles().map((n) => n.mode), [
        RepeatMode.all,
        RepeatMode.one,
        RepeatMode.off,
      ]);
      expect(h.c.queueState.repeat, RepeatMode.off);
    });

    test('only a left counted repeat or reshuffle offers an undo', () async {
      await h.play();
      await h.settle();
      await cycle();
      await cycle();
      await cycle();
      expect(cycles().map((n) => n.undo), everyElement(isNull));
    });
  });

  group('undo', () {
    Future<RepeatCycled> leaveCount() async {
      await h.c.setRepeat(RepeatMode.all);
      await h.play();
      await h.settle();
      await h.c.setRepeatTimes(3);
      await h.settle();
      await cycle();
      return cycles().single;
    }

    test('puts back the mode and the 3 plays left', () async {
      final notice = await leaveCount();
      expect(notice.undo, isNotNull);
      await notice.undo!();
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.all);
      expect(await times(), 3);
      expect(saved('playback.repeat'), 'all');
      expect(saved('playback.repeat_count'), 3);
    });

    test('puts back a reshuffled repeat', () async {
      await h.c.setRepeat(RepeatMode.allShuffled);
      await h.play();
      await h.settle();
      await cycle();
      await cycles().single.undo!();
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.allShuffled);
    });

    test('counted repeat over one: the base was off, it stays off', () async {
      await h.c.setRepeat(RepeatMode.one);
      await h.play();
      await h.settle();
      await h.c.setRepeatTimes(2);
      await h.settle();
      await cycle();
      await cycles().single.undo!();
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.off);
      expect(await times(), 2);
    });

    test('is blocked after the menu changed the mode', () async {
      final notice = await leaveCount();
      await h.c.setRepeat(RepeatMode.one);
      await notice.undo!();
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.one);
      expect(await times(), 0);
    });

    test('is blocked after a change and back to the same value', () async {
      final notice = await leaveCount();
      await h.c.setRepeat(RepeatMode.all);
      await h.c.setRepeat(RepeatMode.off);
      await notice.undo!();
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.off);
      expect(await times(), 0);
    });

    test('is blocked after another cycle', () async {
      final notice = await leaveCount();
      await cycle();
      await notice.undo!();
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.all);
      expect(await times(), 0);
    });

    test('is blocked after a new count was set', () async {
      final notice = await leaveCount();
      await h.c.setRepeatTimes(5);
      await notice.undo!();
      await h.settle();
      expect(await times(), 5);
    });

    test('is blocked after the current entry changed', () async {
      final notice = await leaveCount();
      await h.c.next();
      await h.settle();
      await notice.undo!();
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.off);
      expect(await times(), 0);
    });

    test('is blocked after the queue was replaced', () async {
      final notice = await leaveCount();
      await h.play();
      await h.settle();
      await notice.undo!();
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.off);
      expect(await times(), 0);
    });

    test('is blocked once playback stopped', () async {
      final notice = await leaveCount();
      await h.c.stop();
      await h.settle();
      await notice.undo!();
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.off);
      expect(await times(), 0);
    });

    test('stays blocked after stop and play again', () async {
      final notice = await leaveCount();
      await h.c.stop();
      await h.c.play();
      await h.settle();
      await notice.undo!();
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.off);
      expect(await times(), 0);
    });

    test('stays blocked after next and previous, back on the entry', () async {
      final notice = await leaveCount();
      final first = h.c.queueState.currentItem!.entryId;
      await h.c.next();
      await h.c.previous();
      await h.settle();
      expect(h.c.queueState.currentItem!.entryId, first);
      await notice.undo!();
      await h.settle();
      expect(h.c.queueState.repeat, RepeatMode.off);
      expect(await times(), 0);
    });

    test('after dispose does nothing and does not throw', () async {
      final notice = await leaveCount();
      await h.c.dispose();
      await notice.undo!();
    });

    test('works once: a second call does not set the count again', () async {
      final notice = await leaveCount();
      await notice.undo!();
      await h.settle();
      expect(await times(), 3);
      // A loop plays: the count goes down without any command.
      h.engine.emit(EngineAdvanced(h.engine.nexts.last!.token));
      await h.settle();
      expect(await times(), 2);
      await notice.undo!();
      await h.settle();
      expect(await times(), 2);
    });
  });
}
