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
    for (final id in ids) id: ?answers[id],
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

    test('Play on a song that had opened: a later failure skips it', () async {
      final h = await make();
      await h.play();
      await h.settle();
      await opens(h);
      await h.c.pause();
      await h.settle();
      await h.c.play();
      await h.settle();
      await fail(h);
      expect(stops(h), isEmpty);
      expect(h.notices.whereType<TrackFailed>(), hasLength(1));
      expect(h.c.queueState.current, 1);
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
      (
        const Unplayable(UnplayableReason.sourceLocked, sourceName: 'Drive'),
        PlayFailureKind.accountLocked,
      ),
      (
        const Unplayable(
          UnplayableReason.sourceNotRegistered,
          sourceName: 'Drive',
        ),
        PlayFailureKind.accountUnsupported,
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

  group('Play all asks for nothing', () {
    test('a broken first song is skipped', () async {
      final h = await make();
      await h.c.playTracks(h.tracks, context: ctx);
      await h.settle();
      await fail(h);
      expect(stops(h), isEmpty);
      expect(h.c.queueState.current, 1);
    });

    test('a first song known unplayable is skipped', () async {
      final h = await make();
      answers[h.tracks[0]] = const Unplayable(UnplayableReason.missing);
      await h.c.playTracks(h.tracks, context: ctx);
      await h.settle();
      expect(stops(h), isEmpty);
      expect(h.c.queueState.current, 1);
    });

    test('a seek on an open song does not stop on a later failure', () async {
      final h = await make();
      await h.play();
      await h.settle();
      await opens(h);
      await h.c.seek(const Duration(seconds: 100));
      await h.settle();
      await fail(h);
      expect(stops(h), isEmpty);
      expect(h.c.queueState.current, 1);
    });
  });

  group('playNext and enqueue into an empty queue', () {
    for (final (name, add) in [
      ('playNext', (Harness h, List<TrackId> ids) => h.c.playNext(ids)),
      ('enqueue', (Harness h, List<TrackId> ids) => h.c.enqueue(ids)),
    ]) {
      test('$name of several songs asks for none', () async {
        final h = await make();
        await add(h, h.tracks);
        await h.settle();
        await fail(h);
        expect(stops(h), isEmpty);
      });

      test('$name of one song asks for it', () async {
        final h = await make();
        await add(h, [h.tracks[0]]);
        await h.settle();
        await fail(h);
        expectStopped(h, 0);
      });
    }
  });

  group('the ask does not outlive its entry', () {
    test('100 songs, repeat all, handed over without a gap', () async {
      final h = await make(tracks: 100);
      await h.play();
      await h.settle();
      await opens(h);
      await h.c.setRepeat(RepeatMode.all);
      await h.settle();
      late EngineToken next;
      for (var i = 0; i < 100; i++) {
        next = h.engine.nexts.last!.token;
        h.engine.emit(EngineAdvanced(next));
        // The first song comes round again and has not opened when it fails.
        if (i < 99) {
          h.engine.emit(EngineLoaded(next, const Duration(seconds: 200)));
        }
        await h.settle();
      }
      expect(h.c.queueState.current, 0);
      h.engine.emit(EngineFailed(next, 'could not open the file'));
      await h.settle();
      expect(stops(h), isEmpty);
    });

    test('the engine moved on before the asked song opened', () async {
      final h = await make(tracks: 2);
      await h.play();
      await h.settle();
      await h.c.setRepeat(RepeatMode.all);
      await h.settle();
      h.engine.emit(EngineAdvanced(h.engine.nexts.last!.token));
      await h.settle();
      // Back to the first song without a jump: the second one is gone.
      answers[h.tracks[1]] = const Unplayable(UnplayableReason.missing);
      await h.c.setRepeat(RepeatMode.all);
      await h.settle();
      answers.clear();
      expect(h.c.queueState.current, 0);
      await fail(h);
      expect(stops(h), isEmpty);
    });

    test('the asked song is removed: its successor is skipped', () async {
      final h = await make();
      await h.play();
      await h.settle();
      await h.c.remove({h.c.queueState.items[0].entryId});
      await h.settle();
      await fail(h);
      expect(stops(h), isEmpty);
    });

    test('the removal is undone: the song is not asked any more', () async {
      final h = await make();
      await h.play();
      await h.settle();
      final undo = await h.c.remove({h.c.queueState.items[0].entryId});
      await h.settle();
      await h.c.undo(undo!);
      await h.settle();
      expect(h.c.queueState.current, 0);
      await fail(h);
      expect(stops(h), isEmpty);
    });
  });

  group('offline, then the next song of the notice', () {
    Future<Harness> offline({required int remote, required int locals}) async {
      final port = FakeRemotePlayback()
        ..fallback = const RemoteFailure(
          RemoteFailureKind.offline,
          installId: 'inst-1',
          sourceName: 'Zing',
        );
      final h = await Harness.create(
        tracks: locals,
        remoteTracks: remote,
        remote: port,
      );
      addTearDown(h.close);
      await h.play();
      await h.settle();
      await fail(h);
      await h.settle();
      h.notices.whereType<PausedOffline>().single.next!();
      await h.settle();
      return h;
    }

    test('a local song plays', () async {
      final h = await offline(remote: 1, locals: 1);
      expect(h.engine.loads.last.path, '/music/t0.mp3');
      expect(h.c.intent, PlayIntent.playing);
    });

    test('an online song pauses again with the same notice', () async {
      final h = await offline(remote: 2, locals: 0);
      expect(h.c.queueState.current, 1);
      await fail(h);
      await h.settle();
      expect(h.notices.whereType<PausedOffline>(), hasLength(2));
      expect(h.c.intent, PlayIntent.paused);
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
