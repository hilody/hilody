import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/cleanup_kind.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/data/queue_repository.dart';

import '../support/controller_harness.dart';

void main() {
  late Harness h;
  setUp(() async => h = await Harness.create());
  tearDown(() => h.close());

  int entryAt(int i) => h.c.queueState.items[i].entryId;

  test(
    'removing the current entry while playing loads the next and keeps playing',
    () async {
      await h.play(start: 1);
      await h.settle();
      final token = await h.c.remove({entryAt(1)});
      await h.settle();
      expect(token, isNotNull);
      expect(h.c.queueState.currentItem?.trackId, h.tracks[2]);
      expect(h.c.intent, PlayIntent.playing);
      expect(h.engine.loads, hasLength(2));
      expect(h.engine.lastLoadPlay, isTrue);
    },
  );

  test('removing the current entry while paused stays paused', () async {
    await h.play(start: 1);
    await h.c.pause();
    await h.settle();
    await h.c.remove({entryAt(1)});
    await h.settle();
    expect(h.c.intent, PlayIntent.paused);
    expect(h.engine.lastLoadPlay, isFalse);
  });

  test('removing the last entry falls back to the previous one', () async {
    await h.play(start: 5);
    await h.settle();
    await h.c.remove({entryAt(5)});
    expect(h.c.queueState.currentItem?.trackId, h.tracks[4]);
  });

  test('removing the only entry empties the player', () async {
    final one = await Harness.create(tracks: 1);
    addTearDown(one.close);
    await one.play();
    await one.settle();
    await one.c.remove({one.c.queueState.items.single.entryId});
    await one.settle();
    final now = await one.c.nowPlaying.first;
    expect(now.hasTrack, isFalse);
    expect(now.length, 0);
    expect(one.c.intent, PlayIntent.stopped);
    expect(one.engine.commands.last, 'stop');
    // Undo brings it back and resumes.
  });

  test(
    'undo restores the entries, the current entry and the position',
    () async {
      await h.play(start: 2);
      await h.settle();
      await h.c.seek(const Duration(seconds: 42));
      final before = h.c.queueState;
      final token = await h.c.remove({entryAt(2)});
      await h.settle();
      expect(h.c.queueState.currentItem?.trackId, h.tracks[3]);
      await h.c.undo(token!);
      await h.settle();
      expect(h.c.queueState, before);
      expect(h.c.intent, PlayIntent.playing);
      expect(h.engine.loads.last.path, '/music/t2.mp3');
      expect(h.engine.lastStart, const Duration(seconds: 42));
      expect(
        await QueueRepository(h.db).load(shuffled: false),
        h.c.queueState.items,
      );
    },
  );

  test('undo restores the only entry and playing', () async {
    final one = await Harness.create(tracks: 1);
    addTearDown(one.close);
    await one.play();
    await one.settle();
    final token = await one.c.remove({one.c.queueState.items.single.entryId});
    await one.settle();
    await one.c.undo(token!);
    await one.settle();
    expect(one.c.intent, PlayIntent.playing);
    expect(one.c.queueState.length, 1);
    expect(one.engine.loads, hasLength(2));
  });

  test('only the newest removal can be undone, however late', () async {
    await h.play();
    await h.settle();
    final first = await h.c.remove({entryAt(3)});
    final second = await h.c.remove({entryAt(3)});
    await h.c.undo(first!);
    expect(h.c.queueState.length, 4, reason: 'replaced by the newer removal');
    // The toast starts its own countdown only after it has slid in.
    h.now += 5000;
    await h.c.undo(second!);
    expect(h.c.queueState.length, 5);
  });

  test(
    'a play next inside the window does not break the undo (keys stay unique)',
    () async {
      await h.play();
      await h.settle();
      final token = await h.c.remove({entryAt(1)});
      await h.c.playNext([h.tracks[5]]);
      await h.c.undo(token!);
      await h.settle();
      final keys = {for (final i in h.c.queueState.items) i.sortKey};
      expect(keys, hasLength(h.c.queueState.length));
      expect(h.c.queueState.length, 7);
      expect(
        await QueueRepository(h.db).load(shuffled: false),
        h.c.queueState.items,
      );
    },
  );

  test('replacing the queue drops the undo of the old one', () async {
    await h.play();
    await h.settle();
    final token = await h.c.remove({entryAt(2)});
    await h.play(start: 1);
    await h.c.undo(token!);
    expect(h.c.queueState.length, 6, reason: 'the new queue is untouched');

    final late = await h.c.remove({h.c.queueState.items.last.entryId});
    await h.c.clearQueue();
    await h.c.undo(late!);
    expect(h.c.queueState.length, 0, reason: 'a cleared queue stays empty');
    expect(
      await QueueRepository(h.db).load(shuffled: false),
      h.c.queueState.items,
    );
  });

  test('cleanup removes by kind and returns a token', () async {
    await h.c.playTracks(
      [h.tracks[0], h.tracks[1], h.tracks[0], h.tracks[2]],
      startIndex: 2,
      context: ctx,
    );
    await h.settle();
    expect(await h.c.cleanup(CleanupKind.before), isNotNull);
    expect(h.c.queueState.length, 2);
    expect(await h.c.cleanup(CleanupKind.before), isNull);
    final t = await h.c.cleanup(CleanupKind.allButCurrent);
    expect(h.c.queueState.length, 1);
    await h.c.undo(t!);
    expect(h.c.queueState.length, 2);
  });

  test('cleanup of duplicates keeps the current entry', () async {
    await h.c.playTracks(
      [h.tracks[0], h.tracks[0], h.tracks[0]],
      startIndex: 1,
      context: ctx,
    );
    await h.settle();
    final keptEntry = entryAt(1);
    await h.c.cleanup(CleanupKind.duplicates);
    expect(h.c.queueState.items.single.entryId, keptEntry);
    expect(
      h.engine.loads,
      hasLength(1),
      reason: 'the current entry did not reload',
    );
  });

  test('move changes the next entry that is handed to the engine', () async {
    await h.play();
    await h.settle();
    await h.c.move(entryAt(4), 1);
    await h.settle();
    expect(h.order().sublist(0, 3), [0, 4, 1]);
    expect(h.engine.nexts.last?.path, '/music/t4.mp3');
    expect(
      await QueueRepository(h.db).load(shuffled: false),
      h.c.queueState.items,
    );
  });

  test('pause and stop overrule a pending play; next does not', () async {
    await h.play();
    await h.c.next();
    await h.settle();
    expect(h.c.overrules.value, 0);
    final paused = h.c.pause();
    expect(h.c.overrules.value, 1);
    await paused;
    final stopped = h.c.stop();
    expect(h.c.overrules.value, 2);
    await stopped;
  });

  test(
    'the play button overrules a pending play only when it pauses',
    () async {
      await h.play();
      final paused = h.c.playPause();
      // On the press, before its turn comes.
      expect(h.c.overrules.value, 1);
      await paused;
      expect(h.c.overrules.value, 1);
      await h.c.playPause();
      expect(h.c.overrules.value, 1);
    },
  );

  test('playEntry jumps and plays', () async {
    await h.play();
    await h.c.pause();
    await h.settle();
    final before = h.c.overrules.value;
    final picked = h.c.playEntry(entryAt(3));
    // Counted on the press, before its turn comes.
    expect(h.c.overrules.value, before + 1);
    await picked;
    await h.settle();
    expect(h.c.queueState.current, 3);
    expect(h.c.intent, PlayIntent.playing);
    expect(h.engine.loads.last.path, '/music/t3.mp3');
  });

  test('the engine events come from the controller tokens', () async {
    await h.play();
    await h.settle();
    final t = h.loadedToken;
    expect(t, isA<EngineToken>());
    expect(t.entryId, entryAt(0));
  });

  test('removing a paused current entry persists zero for the replacement without a flush', () async {
    await h.play();
    await h.settle();
    await h.c.seek(const Duration(seconds: 42));
    await h.c.pause();
    await h.settle();
    final entryA = entryAt(0);
    final entryB = entryAt(1);

    await h.c.remove({entryA});
    await h.settle();

    expect(h.settings.read('playback.position_ms'), 0);
    expect(h.settings.read('playback.queue.current_entry'), entryB);

    await h.restart();
    await h.settle();
    expect(h.c.queueState.currentItem?.entryId, entryB);
    expect(h.engine.lastStart, Duration.zero);
  });

  test('undo after removing a paused current entry persists the saved position without a flush', () async {
    await h.play();
    await h.settle();
    await h.c.seek(const Duration(seconds: 42));
    await h.c.pause();
    await h.settle();
    final entryA = entryAt(0);

    final token = await h.c.remove({entryA});
    await h.settle();
    expect(h.settings.read('playback.position_ms'), 0);
    await h.c.undo(token!);
    await h.settle();

    expect(h.settings.read('playback.position_ms'), 42000);
    expect(h.settings.read('playback.queue.current_entry'), entryA);

    await h.restart();
    await h.settle();
    expect(h.c.queueState.currentItem?.entryId, entryA);
    expect(h.engine.lastStart, const Duration(seconds: 42));
  });

  test(
    'undo after removing the only paused entry persists the saved position',
    () async {
      final one = await Harness.create(tracks: 1);
      addTearDown(one.close);
      await one.play();
      await one.settle();
      await one.c.seek(const Duration(seconds: 42));
      await one.c.pause();
      await one.settle();
      final entryA = one.c.queueState.items.single.entryId;

      final token = await one.c.remove({entryA});
      await one.settle();
      expect(one.settings.read('playback.position_ms'), 0);

      await one.c.undo(token!);
      await one.settle();
      expect(one.settings.read('playback.position_ms'), 42000);

      await one.restart();
      await one.settle();
      expect(one.c.queueState.currentItem?.entryId, entryA);
      expect(one.engine.lastStart, const Duration(seconds: 42));
    },
  );

  test('undo before the removal drain restores the saved position and reloads there', () async {
    await h.play();
    await h.settle();
    await h.c.seek(const Duration(seconds: 42));
    await h.c.pause();
    await h.settle();
    final entryA = entryAt(0);

    final gate = Completer<void>();
    h.engine.volumeGate = gate.future;
    final removed = h.c.remove({entryA});
    final hold = h.c.setVolume(50);
    final token = await removed;
    final undone = h.c.undo(token!);
    gate.complete();
    await hold;
    await undone;
    await h.settle();

    expect(h.c.queueState.currentItem?.entryId, entryA);
    expect(h.c.intent, PlayIntent.paused);
    expect(h.settings.read('playback.position_ms'), 42000);
    expect(h.engine.lastStart, const Duration(seconds: 42));

    await h.restart();
    await h.settle();
    expect(h.c.queueState.currentItem?.entryId, entryA);
    expect(h.engine.lastStart, const Duration(seconds: 42));
  });

  test('undo before the removal drain on a one-entry queue restores position and intent', () async {
    final one = await Harness.create(tracks: 1);
    addTearDown(one.close);
    await one.play();
    await one.settle();
    await one.c.seek(const Duration(seconds: 42));
    await one.c.pause();
    await one.settle();
    final entryA = one.c.queueState.items.single.entryId;

    final gate = Completer<void>();
    one.engine.volumeGate = gate.future;
    final removed = one.c.remove({entryA});
    final hold = one.c.setVolume(50);
    final token = await removed;
    final undone = one.c.undo(token!);
    gate.complete();
    await hold;
    await undone;
    await one.settle();

    expect(one.c.queueState.currentItem?.entryId, entryA);
    expect(one.c.intent, PlayIntent.paused);
    expect(one.settings.read('playback.position_ms'), 42000);
    expect(one.engine.lastStart, const Duration(seconds: 42));
  });

  test(
    'first 15 s checkpoint after removing the current entry and after undo',
    () async {
      await h.play();
      await h.settle();
      await h.c.seek(const Duration(seconds: 14));
      await h.c.pause();
      await h.settle();
      expect(h.settings.read('playback.position_ms'), 14000);

      await h.c.remove({entryAt(0)});
      await h.settle();
      expect(h.settings.read('playback.position_ms'), 0);

      await h.c.play();
      await h.settle();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 60)));
      await h.settle();
      for (var s = 1; s <= 14; s++) {
        h.engine.tickPosition(Duration(seconds: s));
      }
      await pumpEventQueue();
      expect(h.settings.read('playback.position_ms'), 0);
      h.engine.tickPosition(const Duration(seconds: 15));
      await pumpEventQueue();
      expect(h.settings.read('playback.position_ms'), 15000);

      // Repeat after undo: B checkpoints at 16 s, undo restores A at 2 s,
      // and A checkpoints 15 s later at 17 s.
      await h.c.seek(const Duration(seconds: 2));
      await h.c.pause();
      await h.settle();
      final entryB = h.c.queueState.currentItem!.entryId;
      final token = await h.c.remove({entryB});
      await h.settle();
      await h.c.play();
      await h.settle();
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 60)));
      await h.settle();
      h.engine.tickPosition(const Duration(seconds: 16));
      await pumpEventQueue();
      expect(h.settings.read('playback.position_ms'), 16000);

      await h.c.undo(token!);
      await h.settle();
      expect(h.c.queueState.currentItem?.entryId, entryB);
      expect(h.settings.read('playback.position_ms'), 2000);

      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 60)));
      await h.settle();
      for (var s = 3; s <= 16; s++) {
        h.engine.tickPosition(Duration(seconds: s));
      }
      await pumpEventQueue();
      expect(h.settings.read('playback.position_ms'), 2000);
      h.engine.tickPosition(const Duration(seconds: 17));
      await pumpEventQueue();
      expect(h.settings.read('playback.position_ms'), 17000);
    },
  );
}
