import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/local_file_check.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';

import '../support/controller_harness.dart';

/// Answers every track in [reasons] with that reason.
class _Unplayables implements PlayableResolver {
  _Unplayables(this.inner, this.reasons);
  final PlayableResolver inner;
  final Map<TrackId, UnplayableReason> reasons;

  @override
  Future<Map<TrackId, Playable>> resolve(List<TrackId> ids) async => {
    ...await inner.resolve(ids),
    for (final id in ids)
      if (reasons[id] case final r?) id: Unplayable(r),
  };
}

void main() {
  /// Paths whose file is gone.
  final gone = <String>{};
  setUp(gone.clear);

  Future<Harness> make({
    int tracks = 8,
    List<int> missing = const [],
    Map<TrackId, UnplayableReason> reasons = const {},
  }) async {
    final h = await Harness.create(
      tracks: tracks,
      wrapResolver: (real) => _Unplayables(real, reasons),
      fileCheck: (path) async =>
          gone.contains(path) ? LocalFileState.missing : LocalFileState.found,
    );
    addTearDown(h.close);
    for (final i in missing) {
      await h.markMissing(h.tracks[i]);
    }
    return h;
  }

  Future<void> fail(Harness h) async {
    h.engine.emit(EngineFailed(h.loadedToken, 'could not open the file'));
    await h.settle();
  }

  Future<void> opens(Harness h) async {
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
    await h.settle();
  }

  Future<Harness> stopped() async {
    final h = await make();
    await h.playUnasked();
    await h.settle();
    for (var i = 0; i < 3; i++) {
      await fail(h);
    }
    return h;
  }

  StoppedAtFailure stop(Harness h) =>
      h.notices.whereType<StoppedAtFailure>().single;

  test('three in a row stop paused at the third', () async {
    final h = await make();
    await h.play();
    await h.settle();
    await opens(h);
    await h.c.next();
    await h.settle();
    for (var i = 0; i < 3; i++) {
      await fail(h);
    }

    expect(h.c.intent, PlayIntent.paused);
    expect(h.c.queueState.current, 3);
    expect((await h.c.position.first).position, Duration.zero);
    expect(stop(h).title, 'T3');
    expect(stop(h).inRow, 3);
    expect(stop(h).allMissing, isFalse);
    expect(h.engine.loads, hasLength(4));
    expect((await h.c.queueView.first).stopped, isFalse);
  });

  test('a stop stays put until the user acts', () async {
    final h = await stopped();
    expect(h.c.queueState.current, 2);
    final entry = h.c.queueState.currentItem?.entryId;
    final loads = h.engine.loads.length;

    await h.c.enqueue([h.tracks[0]]);
    await h.c.setRepeat(RepeatMode.all);
    await h.c.setShuffle(true);
    await h.c.sleepPolicyChanged();
    await h.settle();

    expect(h.c.queueState.currentItem?.entryId, entry);
    expect(h.c.intent, PlayIntent.paused);
    expect(h.engine.loads, hasLength(loads));
    expect(h.notices.whereType<StoppedAtFailure>(), hasLength(1));

    // Play tries the song again; so does a new list.
    await h.c.play();
    await h.settle();
    expect(h.engine.loads, hasLength(loads + 1));
    await fail(h);
    await fail(h);
    await h.play(start: 1);
    await h.settle();
    expect(h.engine.loads.last.path, '/music/t1.mp3');
  });

  test('undoing the removal that led to a stop loads the song again', () async {
    final h = await make(tracks: 2);
    await h.play();
    await h.settle();
    final token = await h.c.remove({h.c.queueState.items[0].entryId});
    await h.settle();
    await fail(h);
    final loads = h.engine.loads.length;

    await h.c.undo(token!);
    await h.settle();

    expect(h.c.queueState.currentItem?.trackId, h.tracks[0]);
    expect(h.engine.loads, hasLength(loads + 1));
    expect(h.engine.loads.last.path, '/music/t0.mp3');
  });

  test('undo after only gone songs are left plays the song again', () async {
    final h = await make(tracks: 3, missing: [2]);
    await h.play(start: 1);
    await h.settle();
    await opens(h);
    final token = await h.c.remove({h.c.queueState.items[1].entryId});
    await h.settle();

    await h.c.undo(token!);
    await h.settle();
    expect(h.c.intent, PlayIntent.playing);
    expect((await h.c.queueView.first).stopped, isFalse);
    await h.c.play();
    await h.settle();
    expect(h.c.queueState.currentItem?.trackId, h.tracks[1]);
  });

  test('undo after the next song failed plays the song again', () async {
    final h = await make(tracks: 2);
    await h.play();
    await h.settle();
    await opens(h);
    final token = await h.c.remove({h.c.queueState.items[0].entryId});
    await h.settle();
    await fail(h);

    await h.c.undo(token!);
    await h.settle();
    expect(h.c.intent, PlayIntent.playing);
    await h.c.play();
    await h.settle();
    expect(h.c.queueState.currentItem?.trackId, h.tracks[0]);
  });

  test(
    'a failure before songs known to be gone rests on the failure',
    () async {
      final h = await make(tracks: 4, missing: [2, 3]);
      await h.play();
      await h.settle();
      await opens(h);
      await h.c.next();
      await h.settle();
      await fail(h);

      expect(h.c.queueState.current, 1);
      expect(h.c.intent, PlayIntent.paused);
      expect(h.notices.last, isA<StoppedAtFailure>());
      expect(stop(h).title, 'T1');
      expect(stop(h).next, isNull);
      expect(h.notices.whereType<QueueEnd>(), isEmpty);
      expect((await h.c.queueView.first).stopped, isFalse);
    },
  );

  test('two failures and fifty gone under repeat all end at once', () async {
    final h = await make(tracks: 52, missing: [for (var i = 2; i < 52; i++) i]);
    await h.playUnasked();
    await h.settle();
    await h.c.setRepeat(RepeatMode.all);
    await h.settle();
    await fail(h);
    await fail(h);

    expect(h.c.queueState.current, 1);
    expect(h.engine.loads, hasLength(2));
    expect(stop(h).inRow, 2);
    expect(stop(h).title, 'T1');
    expect(stop(h).next, isNull);
  });

  test('only known-gone songs left: one notice, Play starts over', () async {
    final h = await make(tracks: 3, missing: [1, 2]);
    await h.play();
    await h.settle();
    await opens(h);
    h.engine.emit(EngineEnded(h.loadedToken));
    await h.settle();

    expect(h.c.intent, PlayIntent.paused);
    expect(h.notices.whereType<TrackSkipped>().single.count, 2);
    expect(h.notices.whereType<QueueEnd>(), isEmpty);
    expect((await h.c.queueView.first).stopped, isTrue);
    await h.c.play();
    await h.settle();
    expect(h.c.queueState.current, 0);
    expect(h.c.intent, PlayIntent.playing);
  });

  test('gone files join; a different reason turns the words neutral', () async {
    gone.addAll(['/music/t0.mp3', '/music/t1.mp3']);
    final h = await make();
    await h.playUnasked();
    await h.settle();
    await fail(h);
    await fail(h);
    var last = h.notices.last as TrackSkipped;
    expect(
      (last.title, last.reason, last.count),
      ('T0', UnplayableReason.missing, 2),
    );

    await h.playUnasked(start: 1);
    await h.settle();
    await fail(h);
    await fail(h);
    last = h.notices.last as TrackSkipped;
    expect((last.title, last.reason, last.count), ('T1', null, 2));
  });

  test('a file that is there but does not open is unreadable', () async {
    final h = await make();
    await h.playUnasked();
    await h.settle();
    await fail(h);
    final notice = h.notices.single as TrackFailed;
    expect((notice.title, notice.cause), ('T0', null));
  });

  test('three gone files are told as gone', () async {
    gone.addAll([for (var i = 0; i < 3; i++) '/music/t$i.mp3']);
    final h = await stopped();
    expect(stop(h).allMissing, isTrue);
    expect(stop(h).failure.kind, PlayFailureKind.fileMissing);
  });

  test('a song that opens in between starts the count over', () async {
    final h = await make();
    await h.playUnasked();
    await h.settle();
    await fail(h);
    await opens(h);
    await h.c.next();
    await h.settle();
    await fail(h);
    await fail(h);

    expect(h.notices.whereType<StoppedAtFailure>(), isEmpty);
    expect(h.c.intent, PlayIntent.playing);
  });

  test('songs known to be gone are not counted', () async {
    final h = await make(tracks: 55, missing: [for (var i = 1; i < 51; i++) i]);
    await h.playUnasked();
    await h.settle();
    await fail(h);
    await fail(h);

    expect(h.notices.whereType<StoppedAtFailure>(), isEmpty);
    expect(h.c.intent, PlayIntent.playing);
    expect(h.c.queueState.current, 52);
  });

  test('next after a stop plays on and counts again', () async {
    final h = await stopped();
    await h.c.next();
    await h.settle();
    expect(h.c.intent, PlayIntent.playing);
    expect(h.c.queueState.current, 3);
    await fail(h);
    await fail(h);
    expect(h.notices.whereType<StoppedAtFailure>(), hasLength(1));
  });

  test('the notice next plays on, and does nothing once moved', () async {
    final h = await stopped();
    final next = stop(h).next!;
    next();
    await h.settle();
    expect(h.c.queueState.current, 3);
    expect(h.c.intent, PlayIntent.playing);

    next();
    await h.settle();
    expect(h.c.queueState.current, 3);
  });

  test('two broken songs under repeat all stop with no next', () async {
    final h = await make(tracks: 2);
    await h.playUnasked();
    await h.settle();
    await h.c.setRepeat(RepeatMode.all);
    await h.settle();
    await fail(h);
    await fail(h);
    expect(h.c.intent, PlayIntent.paused);
    expect(stop(h).next, isNull);
  });

  test('a failure met while paused is skipped and stays paused', () async {
    final h = await make();
    await h.play();
    await h.settle();
    await opens(h);
    await h.c.pause();
    await h.c.next();
    await h.settle();
    await fail(h);
    expect(h.c.queueState.current, 2);
    expect(h.c.intent, PlayIntent.paused);
  });

  test('a mark lasts until the song opens; no track end is told', () async {
    final h = await make(tracks: 2);
    final ends = <Object>[];
    h.c.trackEnds.listen(ends.add);
    await h.play();
    await h.settle();
    await fail(h);
    expect(
      (await h.c.failures.first)[h.tracks[0]]?.kind,
      PlayFailureKind.fileUnreadable,
    );
    expect(ends, isEmpty);

    await h.c.playEntry(h.c.queueState.items[0].entryId);
    await h.settle();
    expect(await h.c.failures.first, contains(h.tracks[0]));
    await opens(h);
    expect(await h.c.failures.first, isEmpty);
  });

  test('each known reason is told as its own', () async {
    for (final (reason, unreadable) in [
      (UnplayableReason.cue, true),
      (UnplayableReason.remote, false),
      (UnplayableReason.hidden, false),
      (UnplayableReason.removedSource, false),
    ]) {
      final reasons = <TrackId, UnplayableReason>{};
      final h = await make(tracks: 2, reasons: reasons);
      reasons[h.tracks[0]] = reason;
      await h.playUnasked();
      await h.settle();
      if (unreadable) {
        expect((h.notices.single as TrackFailed).cause, isNull);
      } else {
        expect((h.notices.single as TrackSkipped).reason, reason);
      }
    }
  });
}
