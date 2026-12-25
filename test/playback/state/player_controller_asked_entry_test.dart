import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/local_file_check.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

/// Answers every track in [answers] with that answer.
class _Unplayables implements PlayableResolver {
  _Unplayables(this.inner, this.answers);
  final PlayableResolver inner;
  final Map<TrackId, Unplayable> answers;

  @override
  Future<Map<TrackId, Playable>> resolve(List<TrackId> ids) async => {
    ...await inner.resolve(ids),
    for (final id in ids)
      if (answers[id] case final a?) id: a,
  };
}

void main() {
  final answers = <TrackId, Unplayable>{};
  var fileState = LocalFileState.found;
  setUp(() {
    answers.clear();
    fileState = LocalFileState.found;
  });

  Future<Harness> make({int tracks = 4}) async {
    final h = await Harness.create(
      tracks: tracks,
      wrapResolver: (real) => _Unplayables(real, answers),
      fileCheck: (_) async => fileState,
    );
    addTearDown(h.close);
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

  List<StoppedAtFailure> stops(Harness h) =>
      h.notices.whereType<StoppedAtFailure>().toList();

  void expectStopped(Harness h, int index) {
    expect(stops(h), hasLength(1));
    expect(h.c.queueState.current, index);
    expect(h.c.intent, PlayIntent.paused);
  }

  group('the asked song stops playback', () {
    test('a tapped song, and a late advance is dropped', () async {
      final h = await make();
      await h.play(start: 1);
      await h.settle();
      final token = h.loadedToken;
      final next = h.engine.nexts.last!.token;
      await fail(h);
      h.engine.emit(EngineAdvanced(next));
      await h.settle();

      expectStopped(h, 1);
      expect(h.c.queueState.length, 4);
      expect(h.loadedToken, token);
      expect(stops(h).single.title, 'T1');
      expect(stops(h).single.next, isNotNull);
      expect(stops(h).single.retry, isNull);
    });

    test('the last song offers no next', () async {
      final h = await make();
      await h.play(start: 3);
      await h.settle();
      await fail(h);
      expect(stops(h).single.next, isNull);
    });

    test('a shuffled start and an AI list skip instead', () async {
      final h = await make();
      await h.play(shuffle: true);
      await h.settle();
      await fail(h);
      await h.playUnasked();
      await h.settle();
      await fail(h);
      expect(stops(h), isEmpty);
    });

    test('an entry tapped in the queue', () async {
      final h = await make();
      await h.playUnasked();
      await h.settle();
      await h.c.playEntry(h.c.queueState.items[2].entryId);
      await h.settle();
      await fail(h);
      expectStopped(h, 2);
    });

    test('Play on a song that never opened', () async {
      final h = await make();
      await h.playUnasked();
      await h.settle();
      await h.c.pause();
      await h.settle();
      await h.c.play();
      await h.settle();
      await fail(h);
      expectStopped(h, 0);
    });

    test('Previous into it, and Previous again goes on back', () async {
      final h = await make();
      await h.play(start: 2);
      await h.settle();
      await opens(h);
      await h.c.previous();
      await h.settle();
      await fail(h);
      expectStopped(h, 1);

      await h.c.previous();
      await h.settle();
      expect(h.c.queueState.current, 0);
      expect(h.engine.loads.last.path, '/music/t0.mp3');
      expect(h.c.intent, PlayIntent.playing);
    });

    test('the notice next plays on', () async {
      final h = await make();
      await h.play();
      await h.settle();
      await fail(h);
      stops(h).single.next!();
      await h.settle();
      expect(h.engine.loads.last.path, '/music/t1.mp3');
      // Nobody asked for that one: it is skipped.
      await fail(h);
      expect(h.c.queueState.current, 2);
      expect(stops(h), hasLength(1));
    });
  });

  group('a song nobody asks for any more is skipped', () {
    test('it opened, the queue came round and it fails now', () async {
      final h = await make(tracks: 2);
      await h.play();
      await h.settle();
      await opens(h);
      await h.c.setRepeat(RepeatMode.all);
      await h.settle();
      h.engine.emit(EngineEnded(h.loadedToken));
      await h.settle();
      await opens(h);
      h.engine.emit(EngineEnded(h.loadedToken));
      await h.settle();
      expect(h.c.queueState.current, 0);
      await fail(h);
      expect(stops(h), isEmpty);
      expect(h.c.queueState.current, 1);
    });

    test('the current song changed before it opened', () async {
      final h = await make();
      await h.play();
      await h.settle();
      await h.c.next();
      await h.settle();
      await fail(h);
      expect(stops(h), isEmpty);
    });

    test('sound coming back asks for nothing', () async {
      final h = await make();
      await h.playUnasked();
      await h.settle();
      await h.c.pauseForSilence(hold: true);
      await h.settle();
      await h.c.resumeFromSilence(null);
      await h.settle();
      await fail(h);
      expect(stops(h), isEmpty);
    });
  });

  group('known to be unplayable before it opens', () {
    for (final (answer, kind) in [
      (const Unplayable(UnplayableReason.missing), PlayFailureKind.fileMissing),
      (const Unplayable(UnplayableReason.noMount), PlayFailureKind.fileMissing),
      (
        const Unplayable(UnplayableReason.unknownTrack),
        PlayFailureKind.fileMissing,
      ),
      (
        const Unplayable(
          UnplayableReason.missing,
          origin: CloudOrigin('u'),
          sourceName: 'Drive',
        ),
        PlayFailureKind.gone,
      ),
      (const Unplayable(UnplayableReason.cue), PlayFailureKind.fileUnreadable),
      (const Unplayable(UnplayableReason.remote), PlayFailureKind.refused),
      (
        const Unplayable(UnplayableReason.hidden),
        PlayFailureKind.removedFromLibrary,
      ),
      (
        const Unplayable(UnplayableReason.removedSource),
        PlayFailureKind.removedFromLibrary,
      ),
      (
        const Unplayable(UnplayableReason.sourceRemoved),
        PlayFailureKind.sourceRemoved,
      ),
      (
        const Unplayable(UnplayableReason.proLocked),
        PlayFailureKind.sourceLocked,
      ),
    ]) {
      test('${answer.reason.name} ${answer.origin ?? ''}', () async {
        final h = await make();
        answers[h.tracks[0]] = answer;
        await h.play();
        await h.settle();

        expectStopped(h, 0);
        final stop = stops(h).single;
        expect(stop.failure.kind, kind);
        expect(stop.failure.sourceName, answer.sourceName);
        expect(stop.retry != null, kind == PlayFailureKind.refused);
        expect(h.engine.loads, isEmpty);
        expect(h.notices.whereType<TrackSkipped>(), isEmpty);

        stop.next!();
        await h.settle();
        expect(h.engine.loads.last.path, '/music/t1.mp3');
      });
    }

    test('a restored song stays silent until Play', () async {
      final h = await make();
      await h.play();
      await h.settle();
      answers[h.tracks[0]] = const Unplayable(UnplayableReason.missing);
      await h.restart();
      await h.settle();
      expect(h.notices, isEmpty);

      await h.c.play();
      await h.settle();
      expectStopped(h, 0);
    });
  });

  test('without the permission even an unasked song stops', () async {
    final h = await make();
    fileState = LocalFileState.noPermission;
    await h.playUnasked();
    await h.settle();
    await fail(h);

    expectStopped(h, 0);
    final stop = stops(h).single;
    expect(stop.failure.kind, PlayFailureKind.noPermission);
    expect(stop.next, isNull);
    expect(stop.inRow, 0);
  });

  test('a source that does not answer offers the next song', () async {
    final port = FakeRemotePlayback()
      ..fallback = const RemoteFailure(
        RemoteFailureKind.busy,
        installId: 'inst-1',
        sourceName: 'Zing',
      );
    final h = await Harness.create(tracks: 1, remoteTracks: 1, remote: port);
    addTearDown(h.close);
    await h.play();
    await h.settle();
    await fail(h);
    await h.settle();

    h.notices.whereType<PausedSourceBusy>().single.next!();
    await h.settle();
    expect(h.engine.loads.last.path, '/music/t0.mp3');
    expect(h.c.intent, PlayIntent.playing);
  });
}
