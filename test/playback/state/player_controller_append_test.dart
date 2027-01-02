import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/queue_repository.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/queue_logic.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

class _FailingRepository extends QueueRepository {
  _FailingRepository(super.db);

  bool fail = false;

  @override
  Future<QueueEdit> apply(QueueEdit edit, int now) {
    if (fail) throw StateError('disk');
    return super.apply(edit, now);
  }
}

/// A new object on every call: two of them are equal, never identical.
PlayContext _list() =>
    PlayContext(PlayContextKind.queue, label: 'List'.toString());

void main() {
  late Harness h;
  late _FailingRepository repo;
  late PlayContext owner;

  setUp(() async {
    h = await Harness.create(makeRepo: (db) => repo = _FailingRepository(db));
    owner = _list();
  });
  tearDown(() => h.close());

  List<TrackId> order() => [for (final i in h.c.queueState.items) i.trackId];

  Future<void> playing({int length = 2}) async {
    await h.c.playTracks(
      h.tracks.sublist(0, length),
      startIndex: 0,
      context: owner,
    );
    await h.settle();
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
    await h.settle();
  }

  test('appends at the end of the queue it was started with', () async {
    await playing();
    expect(await h.c.appendTo(owner, [h.tracks[4]]), isTrue);
    expect(order(), [h.tracks[0], h.tracks[1], h.tracks[4]]);
    expect(h.c.queueState.current, 0);
    expect(h.c.intent, PlayIntent.playing);
    expect(await h.c.appendTo(owner, const []), isFalse);
  });

  test('a clear waiting in the chain wins: nothing is added', () async {
    await playing();
    final cleared = h.c.clearQueue();
    final added = h.c.appendTo(owner, [h.tracks[4]]);
    await cleared;
    expect(await added, isFalse);
    await h.settle();
    expect(order(), isEmpty);
    expect(h.c.intent, PlayIntent.stopped);
  });

  test('another play waiting in the chain keeps its queue', () async {
    await playing();
    final replaced = h.c.playTracks(
      [h.tracks[3]],
      startIndex: 0,
      context: _list(),
    );
    final added = h.c.appendTo(owner, [h.tracks[4]]);
    await replaced;
    expect(await added, isFalse);
    expect(order(), [h.tracks[3]]);
  });

  test('the same list again is another queue', () async {
    await playing();
    final again = _list();
    expect(again, owner);
    await h.c.playTracks(h.tracks.sublist(0, 2), startIndex: 0, context: again);
    expect(await h.c.appendTo(owner, [h.tracks[4]]), isFalse);
    expect(order(), h.tracks.sublist(0, 2));
  });

  for (final paused in [false, true]) {
    test('Next past the end, ${paused ? 'paused' : 'playing'}: the state '
        'stays as it was', () async {
      await playing();
      if (paused) await h.c.pause();
      final intent = h.c.intent;
      await h.c.next();
      await h.c.next();
      await h.c.next();
      await h.settle();
      expect(h.notices.whereType<QueueEnd>(), hasLength(2));
      expect(await h.c.appendTo(owner, [h.tracks[4]]), isTrue);
      await h.settle();
      expect(h.c.intent, intent);
      expect(h.c.queueState.current, 1);
      expect(order().last, h.tracks[4]);
    });
  }

  test('after the queue ran out the added song waits, paused', () async {
    await playing(length: 1);
    h.engine.emit(EngineEnded(h.loadedToken));
    await h.settle();
    expect(h.c.intent, PlayIntent.paused);
    h.engine.commands.clear();
    final loads = h.engine.loads.length;

    expect(await h.c.appendTo(owner, [h.tracks[4]]), isTrue);
    await h.settle();
    expect(h.c.intent, PlayIntent.paused);
    expect(h.engine.commands, isNot(contains('play')));
    expect(h.engine.loads, hasLength(loads));
    expect(h.c.queueState.current, 0);
  });

  test('Play after the queue ran out goes to the added local song', () async {
    await playing(length: 1);
    h.engine.emit(EngineEnded(h.loadedToken));
    await h.settle();
    await h.c.appendTo(owner, [h.tracks[4]]);
    await h.c.play();
    await h.settle();
    expect(h.c.queueState.current, 1);
    expect(h.c.intent, PlayIntent.playing);
  });

  test('Play after the queue ran out goes to the added online song', () async {
    final online = await Harness.create(
      remoteTracks: 2,
      remote: FakeRemotePlayback(),
    );
    addTearDown(online.close);
    await online.c.playTracks([online.tracks[0]], context: owner);
    await online.settle();
    online.engine.emit(
      EngineLoaded(online.loadedToken, const Duration(minutes: 3)),
    );
    online.engine.emit(EngineEnded(online.loadedToken));
    await online.settle();
    await online.c.appendTo(owner, [online.tracks[1]]);
    await online.c.play();
    await online.settle();
    expect(online.c.queueState.current, 1);
    expect(online.engine.loads, hasLength(2));
  });

  test('a sleep fade goes on', () async {
    await playing();
    await h.c.fadeOutForSleep(const Duration(seconds: 10));
    h.engine.commands.clear();
    expect(await h.c.appendTo(owner, [h.tracks[4]]), isTrue);
    await h.settle();
    // The user's volume is not given back, and the ramp still ticks.
    expect(h.engine.commands, isNot(contains('volume:100')));
    expect(h.ticker.active, 1);
  });

  test('every entry removed: nothing is added, and undo still works', () async {
    await playing();
    final token = await h.c.remove({
      for (final i in h.c.queueState.items) i.entryId,
    });
    expect(await h.c.appendTo(owner, [h.tracks[4]]), isFalse);
    expect(order(), isEmpty);
    await h.c.undo(token!);
    expect(order(), h.tracks.sublist(0, 2));
  });

  test('a failed write throws and leaves the queue', () async {
    await playing();
    repo.fail = true;
    await expectLater(
      h.c.appendTo(owner, [h.tracks[4]]),
      throwsA(isA<StateError>()),
    );
    expect(order(), h.tracks.sublist(0, 2));
  });
}
