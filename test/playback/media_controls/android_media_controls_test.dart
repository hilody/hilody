import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/media_controls/noop_media_controls.dart';
import 'package:hilody/src/platform/data/media_controls/android_audio_session_port.dart';
import 'package:hilody/src/platform/data/media_controls/android_media_controls.dart';
import 'package:hilody/src/platform/data/media_controls/android_media_handler.dart';
import 'package:hilody/src/platform/data/media_controls/command_buffer.dart';
import 'package:hilody/src/platform/domain/media_controls.dart';

class FakeSession implements AudioSessionPort {
  bool grant = true;
  bool throws = false;
  final calls = <bool>[];
  final interruption = StreamController<AudioInterruptionEvent>.broadcast();
  final noisy = StreamController<void>.broadcast();

  @override
  Future<bool> setActive(bool active) async {
    calls.add(active);
    if (throws) throw StateError('no audio manager');
    return grant;
  }

  @override
  Stream<AudioInterruptionEvent> get interruptions => interruption.stream;

  @override
  Stream<void> get becomingNoisy => noisy.stream;
}

const _item = MediaControlsItem(
  id: '5',
  title: 'Song',
  artists: ['A', 'B'],
  album: 'Album',
  duration: Duration(seconds: 90),
);

MediaControlsState state({
  bool playing = true,
  bool started = true,
  bool loading = false,
  bool canSeek = true,
  Duration position = Duration.zero,
  double speed = 1,
}) => MediaControlsState(
  playing: playing,
  stopped: false,
  started: started,
  canPlay: true,
  canNext: true,
  canPrevious: true,
  canSeek: canSeek,
  position: position,
  loading: loading,
  speed: speed,
);

void main() {
  late AndroidMediaHandler handler;
  late FakeSession session;
  late AndroidMediaControls controls;
  late List<MediaCommand> seen;

  setUp(() {
    handler = AndroidMediaHandler();
    session = FakeSession();
    controls = AndroidMediaControls(handler, session);
    seen = [];
    controls.commands.listen(seen.add);
  });
  tearDown(() async {
    await controls.dispose();
    await session.interruption.close();
    await session.noisy.close();
  });

  group('command mapping', () {
    test('handler methods become commands', () async {
      await handler.play();
      await handler.pause();
      await handler.stop();
      await handler.skipToNext();
      await handler.skipToPrevious();
      await handler.setShuffleMode(AudioServiceShuffleMode.all);
      await handler.setShuffleMode(AudioServiceShuffleMode.none);
      await handler.setRepeatMode(AudioServiceRepeatMode.one);
      await handler.setRepeatMode(AudioServiceRepeatMode.all);
      await handler.setRepeatMode(AudioServiceRepeatMode.none);
      await pumpEventQueue();
      expect(seen.map((c) => c.runtimeType), [
        Play,
        Pause,
        Stop,
        Next,
        Previous,
        SetShuffle,
        SetShuffle,
        SetRepeat,
        SetRepeat,
        SetRepeat,
      ]);
      // The notification and the headset pause are the user's: they fade.
      expect((seen[1] as Pause).immediate, isFalse);
      expect((seen[5] as SetShuffle).on, isTrue);
      expect((seen[6] as SetShuffle).on, isFalse);
      expect(
        [for (final c in seen.skip(7)) (c as SetRepeat).repeat],
        [MediaRepeat.track, MediaRepeat.playlist, MediaRepeat.none],
      );
    });

    test('headset buttons: media toggles, next and previous', () async {
      await handler.click(MediaButton.media);
      await handler.click(MediaButton.next);
      await handler.click(MediaButton.previous);
      await pumpEventQueue();
      expect(seen.map((c) => c.runtimeType), [PlayPause, Next, Previous]);
    });

    test('seek targets the current item; without one it is dropped', () async {
      await handler.seek(const Duration(seconds: 3));
      await pumpEventQueue();
      expect(seen, isEmpty);
      await controls.update(_item, state());
      await handler.seek(const Duration(seconds: 3));
      await pumpEventQueue();
      final c = seen.single as SetPosition;
      expect((c.id, c.position), ('5', const Duration(seconds: 3)));
    });
  });

  group('cold-start buffer', () {
    test('a command before anyone listens is replayed once', () async {
      final h = AndroidMediaHandler();
      await h.click(MediaButton.media);
      final got = <MediaCommand>[];
      final c = AndroidMediaControls(h, FakeSession());
      c.commands.listen(got.add);
      await pumpEventQueue();
      expect(got.single, isA<PlayPause>());
      await c.dispose();
    });

    test('only the last held command is kept', () async {
      final b = CommandBuffer()
        ..add(const Play())
        ..add(const Next());
      final got = <MediaCommand>[];
      b.stream.listen(got.add);
      await pumpEventQueue();
      expect(got.single, isA<Next>());
      await b.close();
    });

    test('a command older than ten seconds is dropped', () async {
      var now = DateTime(2026);
      final b = CommandBuffer(clock: () => now)..add(const Play());
      now = now.add(const Duration(seconds: 11));
      final got = <MediaCommand>[];
      b.stream.listen(got.add);
      await pumpEventQueue();
      expect(got, isEmpty);
      await b.close();
    });

    test('a command just under ten seconds old is replayed', () async {
      var now = DateTime(2026);
      final b = CommandBuffer(clock: () => now)..add(const Play());
      now = now.add(const Duration(seconds: 9, milliseconds: 900));
      final got = <MediaCommand>[];
      b.stream.listen(got.add);
      await pumpEventQueue();
      expect(got.single, isA<Play>());
      await b.close();
    });

    test(
      'after the listener is there, commands flow straight through',
      () async {
        final b = CommandBuffer();
        final got = <MediaCommand>[];
        b.stream.listen(got.add);
        b.add(const Stop());
        await pumpEventQueue();
        expect(got.single, isA<Stop>());
        await b.close();
      },
    );
  });

  group('published state', () {
    test('item and controls', () async {
      await controls.update(_item, state(position: const Duration(seconds: 4)));
      final item = handler.mediaItem.value!;
      expect(
        (item.id, item.title, item.artist, item.album, item.duration),
        ('5', 'Song', 'A, B', 'Album', const Duration(seconds: 90)),
      );
      final s = handler.playbackState.value;
      expect(s.controls.map((c) => c.action), [
        MediaAction.skipToPrevious,
        MediaAction.pause,
        MediaAction.skipToNext,
      ]);
      expect(s.systemActions, {MediaAction.seek});
      expect(s.playing, isTrue);
      expect(s.processingState, AudioProcessingState.ready);
      expect(s.updatePosition, const Duration(seconds: 4));
    });

    test('paused shows the play control', () async {
      await controls.update(_item, state(playing: false));
      expect(handler.playbackState.value.controls[1].action, MediaAction.play);
    });

    test('not started stays idle: no notification at launch', () async {
      await controls.update(_item, state(playing: false, started: false));
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
    });

    test('no item stays idle even when started', () async {
      await controls.update(null, state());
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
      expect(handler.mediaItem.value, isNull);
    });

    test(
      'clearing the item clears handler metadata and drops later seeks',
      () async {
        await controls.update(_item, state());
        expect(handler.mediaItem.value, isNotNull);
        await controls.update(null, state(playing: false, started: false));
        expect(handler.mediaItem.value, isNull);
        await handler.seek(const Duration(seconds: 10));
        await pumpEventQueue();
        expect(seen.whereType<SetPosition>(), isEmpty);
      },
    );

    test('an identical update publishes nothing', () async {
      await controls.update(_item, state());
      var emitted = 0;
      final sub = handler.playbackState.skip(1).listen((_) => emitted++);
      await controls.update(_item, state());
      await controls.update(_item, state(position: const Duration(seconds: 9)));
      await pumpEventQueue();
      expect(emitted, 0);
      await sub.cancel();
    });

    test('seeked publishes the new position', () async {
      await controls.update(_item, state());
      controls.seeked(const Duration(seconds: 50));
      expect(
        handler.playbackState.value.updatePosition,
        const Duration(seconds: 50),
      );
    });
  });

  group('loading', () {
    late AndroidMediaControls still;
    late AndroidMediaHandler stillHandler;

    setUp(() {
      stillHandler = AndroidMediaHandler();
      still = AndroidMediaControls(
        stillHandler,
        FakeSession(),
        stillClockWhileLoading: true,
      );
    });
    tearDown(() => still.dispose());

    test('loading: playing, ready, speed 0, Pause, fixed position', () async {
      await still.update(
        _item,
        state(loading: true, position: const Duration(seconds: 7)),
      );
      final s = stillHandler.playbackState.value;
      expect(s.playing, isTrue);
      expect(s.processingState, AudioProcessingState.ready);
      expect(s.processingState, isNot(AudioProcessingState.buffering));
      expect(s.speed, 0);
      expect(s.updatePosition, const Duration(seconds: 7));
      expect(s.controls, contains(MediaControl.pause));
      expect(s.controls, isNot(contains(MediaControl.play)));
    });

    test('sound: speed 1 and the true position', () async {
      await still.update(
        _item,
        state(loading: true, position: const Duration(seconds: 7)),
      );
      await still.update(_item, state(position: const Duration(seconds: 9)));
      final s = stillHandler.playbackState.value;
      expect(s.speed, 1);
      expect(s.playing, isTrue);
      expect(s.updatePosition, const Duration(seconds: 9));
    });

    test('a seek during loading keeps the 0', () async {
      await still.update(_item, state(loading: true));
      still.seeked(const Duration(seconds: 3));
      final s = stillHandler.playbackState.value;
      expect(s.speed, 0);
      expect(s.updatePosition, const Duration(seconds: 3));
    });

    test('the seek action is left out while the state cannot seek', () async {
      await still.update(_item, state(loading: true, canSeek: false));
      expect(stillHandler.playbackState.value.systemActions, isEmpty);
      await still.update(_item, state(loading: true));
      expect(stillHandler.playbackState.value.systemActions, {
        MediaAction.seek,
      });
    });

    test('the real speed once there is sound, 0 only while loading', () async {
      await still.update(_item, state(speed: 1.5));
      expect(stillHandler.playbackState.value.speed, 1.5);
      await still.update(_item, state(loading: true, speed: 1.5));
      expect(stillHandler.playbackState.value.speed, 0);
      await still.update(_item, state(speed: 1.5));
      expect(stillHandler.playbackState.value.speed, 1.5);
    });

    test('a new item publishes its own speed at the new position', () async {
      await still.update(
        _item,
        state(position: const Duration(seconds: 31), speed: 1.5),
      );
      const next = MediaControlsItem(id: '6', title: 'Next song');
      await still.update(next, state(speed: 0.75));
      expect(stillHandler.mediaItem.value!.id, next.id);
      expect(stillHandler.playbackState.value.speed, 0.75);
      expect(stillHandler.playbackState.value.updatePosition, Duration.zero);
    });

    test('a speed change publishes at the position it came with', () async {
      await still.update(_item, state(position: const Duration(seconds: 30)));
      await still.update(
        _item,
        state(position: const Duration(seconds: 31), speed: 1.5),
      );
      final s = stillHandler.playbackState.value;
      expect(s.speed, 1.5);
      expect(s.updatePosition, const Duration(seconds: 31));
    });

    test('without the flag (iOS) the speed stays 1', () async {
      await controls.update(_item, state(loading: true));
      final s = handler.playbackState.value;
      expect(s.speed, 1);
      expect(s.playing, isTrue);
      expect(s.processingState, AudioProcessingState.ready);
    });

    test('iOS keeps the real speed while loading, never 0', () async {
      await controls.update(_item, state(loading: true, speed: 1.5));
      final s = handler.playbackState.value;
      expect(s.speed, 1.5);
      expect(s.playing, isTrue);
    });
  });

  group('audio focus', () {
    test('activate asks for focus and reports a denial', () async {
      expect(await controls.activate(), isTrue);
      session.grant = false;
      expect(await controls.activate(), isFalse);
      expect(session.calls, [true, true]);
    });

    test('a failing platform call is a denial, not a throw', () async {
      session.throws = true;
      expect(await controls.activate(), isFalse);
      await controls.deactivate();
    });

    test('deactivate gives focus back', () async {
      await controls.deactivate();
      expect(session.calls, [false]);
    });

    AudioInterruptionEvent begin([
      AudioInterruptionType t = AudioInterruptionType.pause,
    ]) => AudioInterruptionEvent(true, t);
    AudioInterruptionEvent end([
      AudioInterruptionType t = AudioInterruptionType.pause,
    ]) => AudioInterruptionEvent(false, t);

    test('an interruption pauses; its end resumes our own pause', () async {
      await controls.update(_item, state());
      session.interruption.add(begin());
      await pumpEventQueue();
      expect(seen.single, isA<Pause>());
      await controls.update(_item, state(playing: false));
      session.interruption.add(end());
      await pumpEventQueue();
      expect(seen.map((c) => c.runtimeType), [Pause, Play]);
    });

    test(
      'an interruption during a shown load pauses; its end resumes',
      () async {
        await controls.update(_item, state(loading: true, canSeek: false));
        session.interruption.add(begin());
        await pumpEventQueue();
        expect(seen.single, isA<Pause>());
        // The player turns the intent to paused; the load is over.
        await controls.update(_item, state(playing: false));
        session.interruption.add(end());
        await pumpEventQueue();
        expect(seen.map((c) => c.runtimeType), [Pause, Play]);
      },
    );

    test('an end after a user pause sends no Play', () async {
      await controls.update(_item, state(playing: false));
      session.interruption.add(begin());
      session.interruption.add(end());
      await pumpEventQueue();
      expect(seen.whereType<Play>(), isEmpty);
      // The player may still be fading its own pause out: the interruption
      // cuts that short.
      expect((seen.single as Pause).immediate, isTrue);
    });

    test('before anything has played an interruption sends nothing', () async {
      await controls.update(_item, state(playing: false, started: false));
      session.interruption.add(begin());
      session.interruption.add(end());
      await pumpEventQueue();
      expect(seen, isEmpty);
    });

    test(
      'an interruption pause is immediate; the headset pause is not',
      () async {
        await controls.update(_item, state());
        session.interruption.add(begin());
        await pumpEventQueue();
        handler.pause();
        await pumpEventQueue();
        expect(seen.cast<Pause>().map((c) => c.immediate), [true, false]);
      },
    );

    test('an end that says do not resume does nothing', () async {
      await controls.update(_item, state());
      session.interruption.add(begin());
      session.interruption.add(end(AudioInterruptionType.unknown));
      await pumpEventQueue();
      expect(seen.single, isA<Pause>());
    });

    test('ducking is left to the system', () async {
      await controls.update(_item, state());
      session.interruption.add(begin(AudioInterruptionType.duck));
      session.interruption.add(end(AudioInterruptionType.duck));
      await pumpEventQueue();
      expect(seen, isEmpty);
    });

    test(
      'a cancelled pending resume is not sent when the interruption ends',
      () async {
        await controls.update(_item, state());
        session.interruption.add(begin());
        await pumpEventQueue();
        await controls.update(_item, state(playing: false));
        controls.cancelPendingResume();
        session.interruption.add(end());
        await pumpEventQueue();
        expect(seen.map((c) => c.runtimeType), [Pause]);
      },
    );

    test('cancelling with no interruption pending does nothing', () async {
      await controls.update(_item, state());
      controls.cancelPendingResume();
      session.interruption.add(begin());
      await pumpEventQueue();
      await controls.update(_item, state(playing: false));
      session.interruption.add(end());
      await pumpEventQueue();
      expect(seen.map((c) => c.runtimeType), [Pause, Play]);
    });

    test('the no-op controls accept a cancel', () {
      expect(const NoopMediaControls().cancelPendingResume, returnsNormally);
    });

    test('playing again by hand cancels the resume', () async {
      await controls.update(_item, state());
      session.interruption.add(begin());
      await pumpEventQueue();
      await controls.update(_item, state(playing: false));
      await controls.update(_item, state()); // the user pressed play
      session.interruption.add(end());
      await pumpEventQueue();
      expect(seen.map((c) => c.runtimeType), [Pause]);
    });

    test('a second end does not resume twice', () async {
      await controls.update(_item, state());
      session.interruption.add(begin());
      await pumpEventQueue();
      await controls.update(_item, state(playing: false));
      session.interruption.add(end());
      session.interruption.add(end());
      await pumpEventQueue();
      expect(seen.whereType<Play>(), hasLength(1));
    });

    test('becoming noisy pauses at once', () async {
      session.noisy.add(null);
      await pumpEventQueue();
      expect((seen.single as Pause).immediate, isTrue);
    });

    test(
      'becoming noisy during an interruption cancels the pending resume',
      () async {
        await controls.update(_item, state());
        session.interruption.add(begin());
        await pumpEventQueue();
        expect(seen.single, isA<Pause>());
        await controls.update(_item, state(playing: false));
        session.noisy.add(null);
        await pumpEventQueue();
        session.interruption.add(end());
        await pumpEventQueue();
        expect(seen, isNot(contains(isA<Play>())));
        expect(seen.whereType<Pause>(), hasLength(2));
      },
    );

    test('becoming noisy right before an interruption does not resume at interruption end', () async {
      await controls.update(_item, state());
      session.noisy.add(null);
      await pumpEventQueue();
      // Interruption begins before the coalesced paused state update lands.
      session.interruption.add(begin());
      await pumpEventQueue();
      await controls.update(_item, state(playing: false));
      session.interruption.add(end());
      await pumpEventQueue();
      expect(seen, isNot(contains(isA<Play>())));
      expect(seen.whereType<Pause>(), hasLength(2));
    });

    test('a synchronous pause before an interruption blocks resume until a fresh play intent', () async {
      await controls.update(_item, state());
      controls.updatePlaying(false);
      // A metadata refresh while still published as playing must not re-arm resume.
      await controls.update(
        const MediaControlsItem(id: '1', title: 'Updated'),
        state(),
      );
      session.interruption.add(begin());
      await pumpEventQueue();
      await controls.update(_item, state(playing: false));
      session.interruption.add(end());
      await pumpEventQueue();
      expect(seen, isNot(contains(isA<Play>())));

      // A fresh play intent restores resume eligibility before the next update.
      controls.updatePlaying(true);
      session.interruption.add(begin());
      await pumpEventQueue();
      controls.updatePlaying(false);
      session.interruption.add(end());
      await pumpEventQueue();
      expect(seen.whereType<Play>(), hasLength(1));
    });
  });

  test('start is a no-op and update never needs it', () async {
    await controls.update(_item, state());
    expect(handler.mediaItem.value?.id, _item.id);
    expect(handler.playbackState.value.playing, isTrue);
    expect(session.calls, isEmpty);
    await controls.start();
    expect(session.calls, isEmpty);
    expect(handler.mediaItem.value?.id, _item.id);
    expect(handler.playbackState.value.playing, isTrue);
  });
}
