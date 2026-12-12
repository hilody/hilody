import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/play_intent.dart';
import 'package:kanaru/src/playback/domain/playback_loading.dart';
import 'package:kanaru/src/playback/domain/playback_settings.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/playback/domain/repeat_mode.dart';

import '../../support/async_settle.dart';
import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

const _tick = Duration(milliseconds: 25);
const _sleepTick = Duration(milliseconds: 50);
const _wait = Duration(seconds: 2);
const _show = Duration(milliseconds: 500);
const _length = Duration(minutes: 3);

void main() {
  late Harness h;
  late FakeRemotePlayback port;
  tearDown(() => h.close());

  Future<void> fades({int inMs = 0, int outMs = 0}) async {
    await h.settings.write(fadeInMsSetting.key, inMs);
    await h.settings.write(fadeOutMsSetting.key, outMs);
  }

  Future<void> make({
    int tracks = 6,
    int remote = 0,
    bool system = false,
    int inMs = 0,
    int outMs = 0,
  }) async {
    port = FakeRemotePlayback();
    h = await Harness.create(
      tracks: tracks,
      remoteTracks: remote,
      remote: remote > 0 ? port : null,
      systemVolume: system,
    );
    await fades(inMs: inMs, outMs: outMs);
  }

  /// Plays from the first entry and reports the file open.
  Future<void> open() async {
    await h.play();
    await h.settle();
    h.engine.emit(EngineLoaded(h.loadedToken, _length));
    await h.settle();
  }

  /// Open, sounding, 10 s in, with the command log cleared.
  Future<void> playing() async {
    await open();
    h.engine.tickPosition(const Duration(seconds: 10));
    await h.settle();
    h.engine.commands.clear();
  }

  /// Open file, paused, then Play: the fade-in has started (level 0 sent, the
  /// engine reported sound) and the command log is clear.
  Future<void> resumed() async {
    await playing();
    await h.c.pause();
    await h.settle();
    await h.c.play();
    await h.settle();
    h.engine.commands.clear();
  }

  /// Open file, Stop, then Play: the entry loads again with a fade-in (level
  /// 0 sent before the load), the command log is clear. With [hold] the
  /// engine makes no sound, so the fade waits.
  Future<void> restarted({bool hold = false}) async {
    await open();
    await h.c.stop();
    await h.settle();
    h.engine.holdSound = hold;
    h.engine.commands.clear();
    await h.c.play();
    await h.settle();
  }

  /// Moves the monotonic clock and fires one tick of the play / pause ramp,
  /// after the commands before it are done.
  Future<void> ramp(int ms) async {
    await h.settle();
    h.stallMs += ms;
    h.ticker.fireFor(_tick);
    await h.settle();
  }

  Future<void> fallback() async {
    h.failureTicker.fireFor(_wait);
    await h.settle();
  }

  List<String> volumes() =>
      h.engine.commands.where((c) => c.startsWith('volume:')).toList();

  List<String> calls() => List.of(h.engine.commands);

  Future<List<String>> after(Future<void> Function() act) async {
    h.engine.commands.clear();
    await act();
    await h.settle();
    return calls();
  }

  /// No ramp timer and no fallback timer is alive.
  void expectNoTimers() {
    expect(h.ticker.active, 0, reason: 'ramp timer');
    expect(h.failureTicker.active, 0, reason: 'fallback timer');
  }

  /// Time passes, nothing else happens: the fade has really ended.
  Future<void> expectQuiet() async {
    final before = h.engine.commands.length;
    await ramp(5000);
    await fallback();
    expect(h.engine.commands.length, before);
    expectNoTimers();
  }

  group('both fades Off: the engine calls are the old ones', () {
    Future<void> opened() async {
      await make();
      await open();
    }

    test('play from nothing', () async {
      await make();
      expect(await after(h.play), ['volume:100', 'load']);
    });

    test('pause, then play', () async {
      await opened();
      expect(await after(h.c.pause), ['pause']);
      expect(await after(h.c.play), ['play']);
    });

    test('next', () async {
      await opened();
      expect(await after(h.c.next), ['load']);
    });

    test('seek', () async {
      await opened();
      expect(await after(() => h.c.seek(const Duration(seconds: 30))), [
        'seek:30000',
      ]);
    });

    test('stop', () async {
      await opened();
      expect(await after(h.c.stop), ['stop']);
    });

    test('pause while a local file opens', () async {
      await make();
      h.engine.holdSound = true;
      await h.play();
      await h.settle();
      expect(await after(h.c.pause), ['pause']);
    });

    test('pause while a published remote load runs', () async {
      await make(tracks: 0, remote: 3);
      h.engine.holdSound = true;
      await h.play();
      await h.settle();
      await h.settle();
      h.loadingTicker.fireFor(_show);
      await h.settle();
      expect(await after(h.c.pause), ['stop']);
    });

    test('nothing starts a timer', () async {
      await opened();
      await h.c.pause();
      await h.c.play();
      await h.settle();
      expectNoTimers();
    });
  });

  group('the level is base x sleep gain x play gain', () {
    test('a fade-in mid-way scales the user level', () async {
      await make(inMs: 1000);
      await h.c.setVolume(80);
      await resumed();
      await ramp(500);
      expect(volumes(), ['volume:40']);
    });

    test('the sleep gain multiplies with the play gain', () async {
      await make(inMs: 1000);
      await h.c.setVolume(80);
      await resumed();
      await h.c.fadeOutForSleep(const Duration(seconds: 10));
      await ramp(500);
      h.engine.commands.clear();
      h.now += 5000;
      h.ticker.fireFor(_sleepTick);
      await h.settle();
      // 80 x 0.5 x 0.5
      expect(volumes(), ['volume:20']);
    });

    test('a mid-fade volume change goes on at the new scale', () async {
      await make(inMs: 1000);
      await resumed();
      await ramp(500);
      h.engine.commands.clear();
      await h.c.setVolume(50);
      expect(volumes(), ['volume:25']);
      await ramp(250);
      expect(volumes().last, 'volume:38');
      await ramp(500);
      expect(volumes().last, 'volume:50');
    });

    test(
      'system volume: the engine is at 100 until the own level is on',
      () async {
        await make(system: true);
        await open();
        final changed = <String>[];
        h.settings.changes.listen(changed.add);
        h.engine.commands.clear();
        await h.c.setVolume(40);
        expect(volumes(), ['volume:100']);
        await h.c.setOwnVolume(true);
        expect(volumes(), ['volume:100', 'volume:40']);
        await h.c.setOwnVolume(false);
        expect(volumes().last, 'volume:100');
        await h.c.setOwnVolume(true);
        expect(volumes().last, 'volume:40');
        expect(h.settings.read(volumeSetting.key), 40);
        expect(h.settings.read(ownVolumeSetting.key), isTrue);
        await h.settle();
        expect(changed.where((k) => k == volumeSetting.key), [
          volumeSetting.key,
        ], reason: 'only setVolume wrote the level');
      },
    );

    test('system volume: a fade scales 100, not the own level', () async {
      await make(system: true, inMs: 1000);
      await h.c.setVolume(40);
      await resumed();
      await ramp(500);
      expect(volumes(), ['volume:50']);
    });

    test('the own-volume setting is read on start', () async {
      await make(system: true);
      await h.settings.write(volumeSetting.key, 30);
      await h.settings.write(ownVolumeSetting.key, true);
      await h.restart();
      await open();
      expect(h.engine.commands.first, 'volume:30');
    });

    test('a ramp and the mode switch never write the volume', () async {
      final changed = <String>[];
      await make(inMs: 1000, outMs: 300);
      h.settings.changes.listen(changed.add);
      await playing();
      await h.c.pause();
      await ramp(100);
      await ramp(300);
      await h.c.play();
      await ramp(1000);
      await h.c.setOwnVolume(true);
      await h.settle();
      expect(changed, isNot(contains(volumeSetting.key)));
      expect(changed, isNot(contains(volumeBeforeMuteSetting.key)));
      expect(h.settings.read(volumeSetting.key), isNull);
    });
  });

  group('pause', () {
    test('open and sounding, fade-out set: a ramp, then the pause', () async {
      await make(outMs: 300);
      await playing();
      final seeks = <Duration>[];
      h.c.seeks.listen(seeks.add);
      h.engine.tickPosition(const Duration(seconds: 42));
      await h.settle();

      await h.c.pause();
      await h.settle();
      // The intent is paused at once; the engine still plays.
      expect(h.c.intent, PlayIntent.paused);
      expect(calls(), isEmpty);

      await ramp(100);
      await ramp(100);
      expect(volumes(), ['volume:67', 'volume:33']);
      expect(calls().contains('pause'), isFalse);
      await ramp(100);
      expect(calls(), ['volume:67', 'volume:33', 'pause', 'volume:100']);
      expect(seeks.last, const Duration(seconds: 42));
      expect(h.settings.read(positionMsSetting.key), 42000);
      await expectQuiet();
    });

    test('playPause is a user pause too', () async {
      await make(outMs: 300);
      await playing();
      await h.c.playPause();
      await h.settle();
      expect(calls(), isEmpty);
      await ramp(300);
      expect(calls(), ['pause', 'volume:100']);
    });

    test('immediate: one pause, no ramp', () async {
      await make(outMs: 1000);
      await playing();
      expect(await after(() => h.c.pause(immediate: true)), ['pause']);
      expectNoTimers();
    });

    test('fade-out Off: one pause', () async {
      await make(inMs: 300);
      await playing();
      expect(await after(h.c.pause), ['pause']);
    });

    test(
      'a local file still opening: paused at once, level restored',
      () async {
        await make(inMs: 300, outMs: 300);
        await restarted(hold: true);
        expect(h.failureTicker.active, 1);
        expect(await after(h.c.pause), ['pause', 'volume:100']);
        expectNoTimers();
      },
    );

    test('open but not yet sounding: paused at once', () async {
      await make(outMs: 300);
      h.engine.holdSound = true;
      await open();
      h.engine.commands.clear();
      expect(await after(h.c.pause), ['pause']);
    });

    test('a pause too close to the end is plain', () async {
      await make(outMs: 1000);
      await open();
      h.engine.tickPosition(_length - const Duration(milliseconds: 200));
      await h.settle();
      expect(await after(h.c.pause), ['pause']);
    });

    test('near the end the ramp stops 1000 ms before it', () async {
      await make(outMs: 1000);
      await open();
      h.engine.tickPosition(_length - const Duration(milliseconds: 1400));
      await h.settle();
      h.engine.commands.clear();
      await h.c.pause();
      await h.settle();
      // 400 ms are left after the 1000 ms kept free for mpv's advance.
      await ramp(200);
      expect(volumes(), ['volume:50']);
      await ramp(200);
      expect(calls().last, 'volume:100');
      expect(calls().contains('pause'), isTrue);
    });

    test(
      '1040 ms from the end is a plain pause (40 ms after the lead)',
      () async {
        await make(outMs: 1000);
        await open();
        h.engine.tickPosition(_length - const Duration(milliseconds: 1040));
        await h.settle();
        expect(await after(h.c.pause), ['pause']);
      },
    );

    test('the data runs out while fading: the ramp ends at once', () async {
      await make(outMs: 1000);
      await playing();
      await h.c.pause();
      await ramp(100);
      h.engine.setSounding(false);
      await h.settle();
      h.engine.commands.clear();
      await ramp(100);
      expect(calls(), ['pause', 'volume:100']);
    });

    test(
      'a pause that fails at the end retries on the next reconcile',
      () async {
        await make(outMs: 300);
        await playing();
        await h.c.pause();
        h.engine.pauseError = StateError('gone');
        await ramp(300);
        expect(calls(), ['pause', 'pause']);
        expect(volumes(), isEmpty, reason: 'stays silent');
        await ramp(5000);
        expect(calls(), ['pause', 'pause'], reason: 'no timer left to retry');
        h.engine.pauseError = null;
        h.engine.commands.clear();
        await h.c.setRepeat(RepeatMode.all);
        await h.settle();
        expect(calls(), ['pause', 'volume:100']);
      },
    );

    test('the sleep fade level is taken over: it only goes down', () async {
      await make(outMs: 500);
      await playing();
      await h.c.fadeOutForSleep(const Duration(seconds: 10));
      h.now += 5000;
      h.ticker.fireFor(_sleepTick);
      await h.settle();
      expect(volumes(), ['volume:50']);
      await h.c.pause();
      // Half the level is left: half of 500 ms.
      await ramp(125);
      expect(volumes(), ['volume:50', 'volume:25']);
      await ramp(125);
      expect(calls().sublist(calls().length - 2), ['pause', 'volume:100']);
      expect(volumes().indexOf('volume:100'), volumes().length - 1);
    });

    test('a pause over a published remote load stops it, no ramp', () async {
      await make(tracks: 0, remote: 3, inMs: 300, outMs: 300);
      await restarted(hold: true);
      h.loadingTicker.fireFor(_show);
      await h.settle();
      expect(h.c.loadingNow.kind, LoadingKind.opening);
      final released = h.focus.deactivations;
      expect(await after(h.c.pause), ['stop', 'volume:100']);
      expectNoTimers();
      expect(h.focus.deactivations, released, reason: 'the focus is kept');

      // No sound, no notice, however long the stall clocks run.
      await h.advanceStall(const Duration(seconds: 60));
      await h.advanceStall(const Duration(seconds: 60));
      expect(h.notices, isEmpty);
      expect(port.failureCalls, 0);

      // Play loads again, with a fade-in of its own.
      h.engine.holdSound = false;
      expect(await after(h.c.play), ['volume:0', 'load']);
      expect(h.c.intent, PlayIntent.playing);
      await ramp(150);
      expect(volumes().last, 'volume:50');
    });

    test('a pause in a published stall stops the load, no ramp', () async {
      await make(tracks: 0, remote: 3, outMs: 300);
      await open();
      h.engine.tickPosition(const Duration(seconds: 100));
      await h.settle();
      h.engine.setSounding(false);
      await h.settle();
      h.loadingTicker.fireFor(_show);
      await h.settle();
      expect(h.c.loadingNow.kind, LoadingKind.stalled);
      expect(await after(h.c.pause), ['stop']);
      expectNoTimers();
      await h.advanceStall(const Duration(seconds: 60));
      expect(h.notices, isEmpty);
    });

    test('the stall watch sleeps while a pause fades out', () async {
      await make(tracks: 0, remote: 3, outMs: 300);
      port.failures[h.remoteUri(0)] = RemoteFailure(
        RemoteFailureKind.offline,
        installId: 'inst-1',
        sourceName: 'Zing',
      );
      await open();
      h.engine.tickPosition(const Duration(seconds: 60));
      await h.settle();
      expect(h.stallTicker.active, 1);
      await h.c.pause();
      await h.settle();
      expect(h.stallTicker.active, 0);
      await h.advanceStall(const Duration(seconds: 6));
      expect(port.failureCalls, 0);
      expect(h.notices, isEmpty);
      expect(h.c.intent, PlayIntent.paused);
      await ramp(300);
      expect(h.engine.commands, contains('pause'));
      expect(h.notices, isEmpty);
    });

    test(
      'an enqueue during the ramp does not touch the engine or the ramp',
      () async {
        await make(outMs: 300);
        await playing();
        await h.c.pause();
        await ramp(100);
        final timers = h.ticker.made.length;
        h.engine.commands.clear();
        await h.c.enqueue([h.tracks.last]);
        await h.settle();
        await h.c.playNext([h.tracks.last]);
        await h.settle();
        expect(calls().where((c) => c == 'play' || c == 'pause'), isEmpty);
        expect(volumes(), isEmpty);
        expect(h.ticker.made.length, timers);
        expect(h.c.intent, PlayIntent.paused);
        await ramp(200);
        expect(calls().where((c) => c == 'pause'), hasLength(1));
      },
    );
  });

  group('Play during a pause fade', () {
    test('the ramp turns around: no engine call, no focus request', () async {
      await make(inMs: 500, outMs: 300);
      await playing();
      await h.c.pause();
      await ramp(150);
      expect(volumes(), ['volume:50']);
      final focus = h.focus.activations;
      h.engine.commands.clear();
      await h.c.play();
      await h.settle();
      expect(h.stallTicker.active, 0, reason: 'local entry: no stall watch');
      // Half the level is missing: half of 500 ms.
      await ramp(125);
      expect(volumes(), ['volume:75']);
      await ramp(125);
      expect(calls(), ['volume:75', 'volume:100']);
      expect(h.focus.activations, focus);
      expect(h.c.intent, PlayIntent.playing);
      expectNoTimers();
    });

    test('fade-in Off: the level comes back at once', () async {
      await make(outMs: 300);
      await playing();
      await h.c.pause();
      await ramp(150);
      h.engine.commands.clear();
      await h.c.play();
      await h.settle();
      expect(calls(), ['volume:100']);
      expectNoTimers();
    });

    test('the stall watch of a remote entry starts again', () async {
      await make(tracks: 0, remote: 3, inMs: 500, outMs: 300);
      await open();
      h.engine.tickPosition(const Duration(seconds: 60));
      await h.settle();
      await h.c.pause();
      await h.settle();
      expect(h.stallTicker.active, 0);
      await ramp(100);
      await h.c.play();
      await h.settle();
      expect(h.stallTicker.active, 1);
    });
  });

  group('immediate pause during a pause fade', () {
    Future<void> fading() async {
      await make(inMs: 300, outMs: 1000);
      await playing();
      await h.c.pause();
      await ramp(200);
      h.engine.commands.clear();
    }

    test('pause(immediate): one pause, no more steps', () async {
      await fading();
      await h.c.pause(immediate: true);
      await h.settle();
      expect(calls(), ['pause', 'volume:100']);
      await expectQuiet();
    });

    test('the sleep timer pause does the same', () async {
      await fading();
      await h.c.sleepPause();
      await h.settle();
      expect(calls(), ['pause', 'volume:100']);
      await expectQuiet();
    });

    test('Play afterwards asks for focus again', () async {
      await fading();
      await h.c.pause(immediate: true);
      await h.settle();
      final focus = h.focus.activations;
      await h.c.play();
      await h.settle();
      expect(h.focus.activations, focus + 1);
      expect(calls().sublist(calls().length - 2), ['volume:0', 'play']);
    });

    test(
      'an immediate pause with the intent already paused still cuts it',
      () async {
        await fading();
        expect(h.c.intent, PlayIntent.paused);
        await h.c.pause(immediate: true);
        await h.settle();
        expect(calls().where((c) => c == 'pause'), hasLength(1));
      },
    );

    test(
      'an immediate pause while waiting for sound pauses, then restores',
      () async {
        await make(inMs: 300);
        await open();
        await h.c.pause();
        await h.settle();
        h.engine.keepSoundOnPause = true;
        h.engine.commands.clear();
        await h.c.play();
        await h.settle();
        expect(calls(), ['volume:0', 'play']);
        expect(await after(() => h.c.pause(immediate: true)), [
          'pause',
          'volume:100',
        ]);
        expectNoTimers();
      },
    );
  });

  group('fade-in', () {
    test('Play from nothing: level 0 before the load, ramp on sound', () async {
      await make(inMs: 1000);
      await restarted();
      expect(calls(), ['volume:0', 'load']);
      expect(h.failureTicker.active, 0, reason: 'sound came with the load');
      h.engine.emit(EngineLoaded(h.loadedToken, _length));
      await h.settle();
      h.engine.commands.clear();
      await ramp(250);
      await ramp(250);
      expect(volumes(), ['volume:25', 'volume:50']);
      await ramp(500);
      expect(volumes().last, 'volume:100');
      await expectQuiet();
    });

    test('the ramp starts from the sound, not from the Play', () async {
      await make(inMs: 1000);
      await restarted(hold: true);
      h.stallMs += 700;
      h.engine.holdSound = false;
      h.engine.setSounding(true);
      await h.settle();
      h.engine.commands.clear();
      await ramp(500);
      expect(volumes(), ['volume:50']);
    });

    test('after Stop', () async {
      await make(inMs: 1000);
      await open();
      await h.c.stop();
      await h.settle();
      h.engine.commands.clear();
      await h.c.play();
      await h.settle();
      expect(calls(), ['volume:0', 'load']);
      await ramp(500);
      expect(volumes().last, 'volume:50');
    });

    test('after a load stopped by Pause', () async {
      await make(tracks: 0, remote: 3, inMs: 1000);
      h.engine.holdSound = true;
      await h.play();
      await h.settle();
      h.loadingTicker.fireFor(_show);
      await h.settle();
      await h.c.pause();
      await h.settle();
      h.engine.holdSound = false;
      h.engine.commands.clear();
      await h.c.play();
      await h.settle();
      expect(calls(), ['volume:0', 'load']);
      await ramp(500);
      expect(volumes().last, 'volume:50');
    });

    test('for a remote song held by a source pause', () async {
      await make(tracks: 0, remote: 3, inMs: 1000);
      port.failures[h.remoteUri(0)] = RemoteFailure(
        RemoteFailureKind.busy,
        installId: 'inst-1',
        sourceName: 'Zing',
      );
      h.engine.failEveryRemoteLoad = true;
      await h.play();
      await h.settle();
      await h.settle();
      expect(h.c.intent, PlayIntent.paused);
      expect(h.ticker.active, 0);
      h.engine.failEveryRemoteLoad = false;
      port.failures.clear();
      h.engine.commands.clear();
      await h.c.play();
      await h.settle();
      expect(calls(), ['volume:0', 'load']);
      await ramp(500);
      expect(volumes().last, 'volume:50');
    });

    test('Resume of an open file', () async {
      await make(inMs: 1000);
      await playing();
      await h.c.pause();
      await h.settle();
      h.engine.commands.clear();
      await h.c.play();
      await h.settle();
      expect(calls().take(2), ['volume:0', 'play']);
      await ramp(500);
      expect(volumes().last, 'volume:50');
    });

    test(
      'Play then Next in one burst: the next song does not fade in',
      () async {
        await make(inMs: 1000);
        await playing();
        await h.c.pause();
        await h.settle();
        h.engine.commands.clear();
        unawaited(h.c.play());
        unawaited(h.c.next());
        await h.settle();
        expect(calls(), ['load']);
        expect(volumes(), isEmpty);
        expectNoTimers();
      },
    );

    test('Play then Stop in one burst leaves nothing armed', () async {
      await make(inMs: 1000);
      await open();
      await h.c.pause();
      await h.settle();
      unawaited(h.c.play());
      unawaited(h.c.stop());
      await h.settle();
      h.engine.commands.clear();
      // A start that is not a user's Play never fades in.
      await h.c.playEntry(h.c.queueState.items.first.entryId);
      await h.settle();
      expect(calls(), ['load']);
    });

    test('Pause and Play in one burst, then a stall that recovers', () async {
      await make(inMs: 1000, outMs: 300);
      await playing();
      unawaited(h.c.pause());
      unawaited(h.c.play());
      await h.settle();
      expect(calls(), isEmpty);
      h.engine.setSounding(false);
      await h.settle();
      h.engine.setSounding(true);
      await h.settle();
      expect(calls(), isEmpty);
      expectNoTimers();
    });

    test(
      'after a Pause and Play burst a skipped-to entry does not fade in',
      () async {
        await make(tracks: 1, remote: 2, inMs: 1000);
        await playing();
        unawaited(h.c.pause());
        unawaited(h.c.play());
        await h.settle();
        expect(calls(), isEmpty);
        // The source goes away: the player skips to the next playable entry and
        // loads it. That load is no Play of the user's, so it does not fade in.
        port.removed.add('inst-1');
        port.failures[h.remoteUri(0)] = RemoteFailure(
          RemoteFailureKind.sourceRemoved,
          installId: 'inst-1',
          sourceName: 'Zing',
        );
        h.engine.emit(EngineFailed(h.loadedToken, 'gone'));
        await h.settle();
        await h.settle();
        expect(h.engine.loads, hasLength(2));
        expect(volumes(), isEmpty);
        expectNoTimers();
      },
    );

    test(
      'an enqueue while waiting or fading does not cancel the fade',
      () async {
        await make(inMs: 1000);
        await restarted(hold: true);
        await h.c.enqueue([h.tracks.last]);
        await h.settle();
        expect(h.failureTicker.active, 1, reason: 'still waiting');
        h.engine.holdSound = false;
        h.engine.setSounding(true);
        await h.settle();
        await ramp(250);
        await h.c.enqueue([h.tracks.last]);
        await h.settle();
        expect(h.ticker.active, 1, reason: 'still fading in');
        h.engine.commands.clear();
        await ramp(250);
        expect(volumes(), ['volume:50']);
      },
    );

    test(
      'a pause while the engine starts a fade-in lands after the play',
      () async {
        await make(inMs: 1000);
        await playing();
        await h.c.pause();
        await h.settle();
        h.engine.commands.clear();
        final gate = Completer<void>();
        h.engine.volumeGate = gate.future;
        unawaited(h.c.play());
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(calls(), ['volume:0'], reason: 'the engine is still busy');
        final paused = h.c.pause();
        gate.complete();
        await paused;
        await h.settle();
        h.engine.volumeGate = null;
        expect(calls(), ['volume:0', 'play', 'pause', 'volume:100']);
        expectNoTimers();
      },
    );

    test('a failed volume send plays at the normal level', () async {
      await make(inMs: 1000);
      await open();
      await h.c.pause();
      await h.settle();
      h.engine.volumeGate = Future<void>.error(StateError('gone'));
      unawaited(h.engine.volumeGate!.catchError((Object _) {}));
      await h.c.play();
      await h.settle();
      expect(h.failureTicker.active, 0);
      expect(h.ticker.active, 0);
      h.engine.volumeGate = null;
      h.engine.commands.clear();
      await ramp(500);
      expect(calls(), isEmpty);
    });
  });

  group('fade-in never leaves the song silent', () {
    /// Open file, paused, with the engine told nothing when it resumes.
    Future<void> resumeSilent({bool always = false}) async {
      await make(inMs: 1000);
      h.engine.soundAlways = always;
      await playing();
      h.engine.keepSoundOnPause = true;
      await h.c.pause();
      await h.settle();
      h.engine.commands.clear();
      await h.c.play();
      await h.settle();
      expect(calls(), ['volume:0', 'play']);
      expect(h.failureTicker.active, 1);
      expect(h.ticker.active, 0, reason: 'no proof of sound yet');
    }

    test('no sounding change on resume: the next forward tick', () async {
      await resumeSilent();
      h.engine.tickPosition(const Duration(seconds: 11));
      await h.settle();
      expect(h.ticker.active, 1);
      expect(h.failureTicker.active, 0);
      h.engine.commands.clear();
      await ramp(500);
      expect(volumes(), ['volume:50']);
    });

    test('no sounding change on resume: else the fallback', () async {
      await resumeSilent();
      await fallback();
      expect(h.ticker.active, 1);
      h.engine.commands.clear();
      await ramp(500);
      expect(volumes(), ['volume:50']);
    });

    test('an engine that says sounding all the time', () async {
      await resumeSilent(always: true);
      await fallback();
      h.engine.commands.clear();
      await ramp(1000);
      expect(volumes(), ['volume:100']);
    });

    test('a tick that does not move proves nothing', () async {
      await resumeSilent();
      h.engine.tickPosition(const Duration(seconds: 10));
      await h.settle();
      expect(h.ticker.active, 0);
    });

    test(
      'an engine that never reports sound is audible after the fallback',
      () async {
        await make(inMs: 1000);
        await restarted(hold: true);
        h.engine.emit(EngineLoaded(h.loadedToken, _length));
        await h.settle();
        expect(h.failureTicker.active, 1);
        h.engine.commands.clear();
        await fallback();
        expect(h.ticker.active, 1);
        await ramp(500);
        expect(volumes(), ['volume:50']);
      },
    );

    test('a file still opening stays at 0 and ramps later', () async {
      await make(inMs: 1000);
      await restarted(hold: true);
      h.engine.commands.clear();
      await fallback();
      expect(calls(), isEmpty);
      expect(h.failureTicker.active, 1, reason: 'waits again');
      expect(h.ticker.active, 0);
      h.engine.emit(EngineLoaded(h.loadedToken, _length));
      await h.settle();
      await fallback();
      expect(h.ticker.active, 1);
      await ramp(500);
      expect(volumes(), ['volume:50']);
    });

    test('a load that never opens: after 10 s the level is back', () async {
      await make(inMs: 1000);
      await restarted(hold: true);
      h.engine.commands.clear();
      for (var i = 0; i < 4; i++) {
        await fallback();
        expect(calls(), isEmpty, reason: 'fire ${i + 1}');
      }
      await fallback();
      expect(calls(), ['volume:100']);
      expectNoTimers();
    });

    test('a load that reports sound but never a length is audible', () async {
      await make(inMs: 1000);
      await restarted();
      // Sound came with the load; no EngineLoaded ever.
      await ramp(1000);
      expect(volumes().last, 'volume:100');
    });

    test('a late callback of a replaced wait does nothing', () async {
      await make(inMs: 1000);
      await restarted(hold: true);
      await h.c.pause();
      await h.settle();
      h.engine.commands.clear();
      h.failureTicker.fireCancelled();
      h.ticker.fireCancelled();
      await h.settle();
      expect(calls(), isEmpty);
    });
  });

  group('every way out of a fade', () {
    /// A fade-in half way, on the first entry.
    Future<void> fadingIn() async {
      await make(inMs: 1000);
      await resumed();
      await ramp(300);
      expect(volumes().last, 'volume:30');
      h.engine.commands.clear();
    }

    /// A pause fade half way, on the first entry.
    Future<void> fadingOut() async {
      await make(outMs: 1000);
      await playing();
      await h.c.pause();
      await ramp(500);
      h.engine.commands.clear();
    }

    Future<void> settledAt100({bool paused = false}) async {
      await h.settle();
      expect(volumes().last, 'volume:100');
      if (paused) expect(calls(), contains('pause'));
      await expectQuiet();
    }

    final inExits = <String, Future<void> Function()>{
      'seek': () => h.c.seek(const Duration(seconds: 30)),
      'immediate pause': () => h.c.pause(immediate: true),
      'stop': () => h.c.stop(),
      'next (the new entry does not fade in)': () => h.c.next(),
      'the queue is emptied': () => h.c.clearQueue(),
      'the current entry is removed': () =>
          h.c.remove({h.c.queueState.currentItem!.entryId}),
      'the file fails': () async =>
          h.engine.emit(EngineFailed(h.loadedToken, 'bad file')),
      'the engine ends the file': () async =>
          h.engine.emit(EngineEnded(h.loadedToken)),
      'the engine moves on': () async =>
          h.engine.emit(EngineAdvanced(h.engine.nexts.last!.token)),
    };
    for (final MapEntry(:key, :value) in inExits.entries) {
      test('fading in: $key', () async {
        await fadingIn();
        await value();
        await settledAt100();
        if (key.startsWith('next')) expect(volumes(), ['volume:100']);
      });
    }

    final outExits = <String, Future<void> Function()>{
      'seek': () => h.c.seek(const Duration(seconds: 30)),
      'stop': () => h.c.stop(),
      'next': () => h.c.next(),
      'the queue is emptied': () => h.c.clearQueue(),
      'the file fails': () async =>
          h.engine.emit(EngineFailed(h.loadedToken, 'bad file')),
      'the engine ends the file': () async =>
          h.engine.emit(EngineEnded(h.loadedToken)),
    };
    for (final MapEntry(:key, :value) in outExits.entries) {
      test('fading out: $key pauses the engine, then the level', () async {
        await fadingOut();
        await value();
        await settledAt100(paused: true);
        expect(
          calls().indexOf('pause'),
          lessThan(calls().indexOf('volume:100')),
        );
      });
    }

    test('fading out: the engine moves on to the next entry', () async {
      await fadingOut();
      final next = h.engine.nexts.last!.token;
      h.engine.emit(EngineAdvanced(next));
      h.engine.emit(EngineLoaded(next, _length));
      await h.settle();
      expect(h.c.queueState.current, 1);
      expect(h.c.intent, PlayIntent.paused);
      expect(calls().where((c) => c == 'pause'), isNotEmpty);
      expect(calls(), contains('seek:0'));
      expect(volumes().last, 'volume:100');
      await expectQuiet();
    });

    test(
      'focus denied on the start of a fade-in leaves nothing armed',
      () async {
        await make(inMs: 1000);
        await open();
        await h.c.pause();
        await h.settle();
        h.focus.grant = false;
        h.engine.commands.clear();
        await h.c.play();
        await h.settle();
        expect(calls(), isEmpty);
        expect(h.c.intent, PlayIntent.paused);
        h.focus.grant = true;
        await h.c.setRepeat(RepeatMode.all);
        await h.settle();
        expect(calls(), isEmpty);
        expectNoTimers();
      },
    );

    test('focus denied on the load of a fade-in', () async {
      await make(inMs: 1000);
      h.focus.grant = false;
      await h.play();
      await h.settle();
      expect(h.engine.commands, ['volume:100', 'load']);
      expect(h.c.intent, PlayIntent.paused);
      expectNoTimers();
    });

    test(
      'a remote entry held by a paused source leaves nothing armed',
      () async {
        await make(tracks: 0, remote: 3, inMs: 1000);
        // A rate limit pauses the install on the clock, not until a Play.
        port.failures[h.remoteUri(0)] = RemoteFailure(
          RemoteFailureKind.rateLimited,
          installId: 'inst-1',
          sourceName: 'Zing',
          until: DateTime.fromMillisecondsSinceEpoch(h.now + 60000),
          pauseLength: const Duration(seconds: 60),
        );
        h.engine.failEveryRemoteLoad = true;
        await h.play();
        await h.settle();
        await h.settle();
        expect(h.c.intent, PlayIntent.paused);
        h.engine.failEveryRemoteLoad = false;
        h.engine.commands.clear();
        // The install is still paused: Play is held, not opened.
        await h.c.play();
        await h.settle();
        expect(h.c.intent, PlayIntent.paused);
        expect(h.engine.loads, hasLength(1));
        expect(volumes(), isEmpty);
        expectNoTimers();
      },
    );

    test('a remote failure while waiting restores the level', () async {
      await make(tracks: 0, remote: 3, inMs: 1000);
      await restarted(hold: true);
      h.engine.commands.clear();
      h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
      await h.settle();
      await h.settle();
      expect(volumes(), contains('volume:100'));
      expectNoTimers();
    });

    test('the sleep gain stays: base x sleep gain', () async {
      await make(inMs: 1000);
      await resumed();
      await ramp(300);
      await h.c.fadeOutForSleep(const Duration(seconds: 10));
      h.now += 5000;
      h.ticker.fireFor(_sleepTick);
      await h.settle();
      expect(volumes().last, 'volume:15');
      h.engine.commands.clear();
      // The end of a file is no command: the sleep fade keeps its level.
      h.engine.emit(EngineEnded(h.loadedToken));
      await h.settle();
      expect(volumes().first, 'volume:50');
    });

    test('dispose cancels both timers, nothing is sent after it', () async {
      await fadingIn();
      final dispose = h.c.dispose();
      h.stallMs += 100;
      h.ticker.fire();
      await dispose;
      final after = h.engine.commands.length;
      h.ticker.fire();
      h.failureTicker.fire();
      await pumpEventQueue();
      expect(h.ticker.active, 0);
      expect(h.engine.commands.length, after);

      await h.restart();
      await fades(inMs: 1000);
      await restarted(hold: true);
      expect(h.failureTicker.active, 1);
      await h.c.dispose();
      expect(h.failureTicker.active, 0);
      h.failureTicker.fireCancelled();
      await pumpEventQueue();
    });
  });

  group('failed engine calls and the guards around a fade', () {
    test('a failed last ramp step sends the level again', () async {
      await make(inMs: 1000);
      await resumed();
      await ramp(900);
      h.engine.commands.clear();
      h.engine.volumeFailures = 1;
      await ramp(100);
      expect(volumes(), ['volume:100', 'volume:100']);
      await expectQuiet();
    });

    test(
      'a pause that failed at the end keeps a later volume silent',
      () async {
        await make(outMs: 300);
        await playing();
        await h.c.pause();
        await h.settle();
        h.engine.pauseError = StateError('gone');
        await ramp(300);
        h.engine.commands.clear();
        await h.c.setVolume(90);
        await h.settle();
        expect(volumes(), isEmpty, reason: 'paused in the UI, not audible');
        h.engine.pauseError = null;
        h.engine.commands.clear();
        await h.c.setRepeat(RepeatMode.all);
        await h.settle();
        expect(calls(), ['pause', 'volume:90']);
      },
    );

    test('a pause that failed on settle keeps the level low', () async {
      await make(outMs: 1000);
      await playing();
      await h.c.pause();
      await h.settle();
      await ramp(500);
      h.engine.pauseError = StateError('gone');
      h.engine.commands.clear();
      await h.c.seek(const Duration(seconds: 30));
      await h.settle();
      expect(volumes(), isEmpty);
      expect(calls(), contains('seek:30000'));
    });

    test(
      'a Play queued during a fade-out makes no timer after dispose',
      () async {
        await make(inMs: 500, outMs: 1000);
        await playing();
        await h.c.pause();
        await h.settle();
        final gate = Completer<void>();
        h.engine.volumeGate = gate.future;
        h.stallMs += 100;
        h.ticker.fireFor(_tick);
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        unawaited(h.c.play());
        final disposed = h.c.dispose();
        gate.complete();
        await disposed;
        expect(h.ticker.active, 0);
        expect(h.failureTicker.active, 0);
      },
    );

    test('a resume in flight at dispose makes no fallback timer', () async {
      await make(inMs: 1000);
      await playing();
      await h.c.pause();
      await h.settle();
      final gate = Completer<void>();
      h.engine.volumeGate = gate.future;
      unawaited(h.c.play());
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      final disposed = h.c.dispose();
      gate.complete();
      await disposed;
      expect(h.failureTicker.active, 0);
      expect(h.ticker.active, 0);
    });

    test('Stop during a fade-in gives the level back after the stop', () async {
      await make(inMs: 1000);
      await resumed();
      await ramp(300);
      expect(await after(h.c.stop), ['stop', 'volume:100']);
    });

    test(
      'Next during a fade-in keeps the level low until the focus answers',
      () async {
        h = await Harness.create(
          focusTimeout: const Duration(milliseconds: 150),
        );
        await fades(inMs: 1000);
        await resumed();
        await ramp(300);
        h.focus.hang = true;
        h.engine.commands.clear();
        unawaited(h.c.next());
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(volumes(), isEmpty, reason: 'the old song is still at 30 %');
        await until(
          () => h.c.intent == PlayIntent.paused,
          what: 'the focus timeout',
        );
        await h.settle();
        expect(h.c.intent, PlayIntent.paused);
        expect(
          volumes().last,
          'volume:100',
          reason: 'denied: the level is back',
        );
      },
    );

    test('Next during a fade-in restores right before the load', () async {
      await make(inMs: 1000);
      await resumed();
      await ramp(300);
      expect(await after(h.c.next), ['volume:100', 'load']);
    });

    test('Play after the queue ended and Stop still fades in', () async {
      await make(tracks: 1, inMs: 1000);
      await open();
      h.engine.emit(EngineEnded(h.loadedToken));
      await h.settle();
      await h.c.stop();
      await h.settle();
      expect(await after(h.c.play), ['volume:0', 'load']);
    });

    test('the last song ending during a fade-out settles', () async {
      await make(tracks: 1, outMs: 1000);
      await playing();
      await h.c.pause();
      await h.settle();
      await ramp(500);
      h.engine.commands.clear();
      h.engine.emit(EngineEnded(h.loadedToken));
      await h.settle();
      expect(volumes().last, 'volume:100');
      await expectQuiet();
    });

    test('at most one ramp step waits in the chain', () async {
      await make(inMs: 1000);
      await resumed();
      final gate = Completer<void>();
      h.engine.volumeGate = gate.future;
      h.stallMs += 100;
      for (var i = 0; i < 5; i++) {
        h.ticker.fireFor(_tick);
        await Future<void>.delayed(Duration.zero);
      }
      gate.complete();
      await h.settle();
      expect(volumes(), hasLength(1));
    });

    test(
      'the stall watch stays off when the file reports loaded in a fade-out',
      () async {
        await make(tracks: 0, remote: 3, outMs: 300);
        await open();
        h.engine.tickPosition(const Duration(seconds: 60));
        await h.settle();
        await h.c.pause();
        await h.settle();
        expect(h.stallTicker.active, 0);
        h.engine.emit(EngineLoaded(h.loadedToken, _length));
        await h.settle();
        expect(h.stallTicker.active, 0);
      },
    );

    test('a stall check queued just before a fade-out does nothing', () async {
      await make(tracks: 0, remote: 3, outMs: 300);
      await open();
      h.engine.tickPosition(const Duration(seconds: 60));
      await h.settle();
      h.stallMs += 5000;
      // The stall ticker fires in the middle of the reconcile that starts the
      // fade-out (outside the chain's zone, as a timer does), so its check is
      // queued behind it.
      h.engine.onSetNext = () => Zone.root.run(h.stallTicker.fire);
      unawaited(h.c.playNext([h.tracks.last]));
      unawaited(h.c.pause());
      await h.settle();
      await h.settle();
      expect(port.failureCalls, 0);
      expect(h.notices, isEmpty);
    });

    test(
      'a Pause and Play burst leaves nothing armed for a later reload',
      () async {
        await make(tracks: 1, remote: 2, inMs: 1000);
        await playing();
        unawaited(h.c.pause());
        unawaited(h.c.play());
        await h.settle();
        port.removed.add('inst-1');
        port.failures[h.remoteUri(0)] = RemoteFailure(
          RemoteFailureKind.sourceRemoved,
          installId: 'inst-1',
          sourceName: 'Zing',
        );
        // The stall check finds the source gone and reloads: not a Play.
        await h.advanceStall(const Duration(seconds: 5));
        await h.settle();
        expect(h.engine.loads, hasLength(2));
        expect(volumes(), isEmpty);
        expectNoTimers();
      },
    );
  });

  group('denied focus, failed rest pause and held entries during a fade-in', () {
    test(
      'Next, focus denied, local entry: the level comes after the load',
      () async {
        h = await Harness.create(
          focusTimeout: const Duration(milliseconds: 150),
        );
        await fades(inMs: 1000);
        await resumed();
        await ramp(300);
        h.focus.hang = true;
        h.engine.commands.clear();
        await h.c.next();
        await until(
          () => h.c.intent == PlayIntent.paused,
          what: 'the focus timeout',
        );
        await h.settle();
        expect(h.c.intent, PlayIntent.paused);
        expect(calls().indexOf('load'), isNonNegative);
        expect(
          calls().indexOf('volume:100'),
          greaterThan(calls().indexOf('load')),
        );
      },
    );

    test(
      'Next, focus denied, remote entry: the level comes after the stop',
      () async {
        port = FakeRemotePlayback();
        h = await Harness.create(
          tracks: 0,
          remoteTracks: 3,
          remote: port,
          focusTimeout: const Duration(milliseconds: 150),
        );
        await fades(inMs: 1000);
        await resumed();
        await ramp(300);
        h.focus.hang = true;
        h.engine.commands.clear();
        await h.c.next();
        await until(
          () => h.c.intent == PlayIntent.paused,
          what: 'the focus timeout',
        );
        await h.settle();
        expect(h.c.intent, PlayIntent.paused);
        expect(calls().indexOf('stop'), isNonNegative);
        expect(
          calls().indexOf('volume:100'),
          greaterThan(calls().indexOf('stop')),
        );
      },
    );

    test('an advance during a fade-out with a pause that keeps failing stays silent', () async {
      await make(outMs: 1000);
      await playing();
      await h.c.pause();
      await h.settle();
      await ramp(500);
      h.engine.pauseError = StateError('gone');
      h.engine.commands.clear();
      final next = h.engine.nexts.last!.token;
      h.engine.emit(EngineAdvanced(next));
      h.engine.emit(EngineLoaded(next, _length));
      await h.settle();
      expect(h.c.intent, PlayIntent.paused);
      expect(volumes(), isEmpty, reason: 'no level over a playing engine');
      h.engine.pauseError = null;
      h.engine.commands.clear();
      await h.c.setRepeat(RepeatMode.all);
      await h.settle();
      expect(calls(), ['pause', 'volume:100']);
    });

    for (final waiting in [true, false]) {
      test(
        'a remote entry held by a paused source in ${waiting ? 'waiting' : 'fadingIn'} gets the level back',
        () async {
          port = FakeRemotePlayback();
          h = await Harness.create(tracks: 1, remoteTracks: 2, remote: port);
          await fades(inMs: 1000);
          // A rate limit pauses the install on the clock.
          port.failures[h.remoteUri(0)] = RemoteFailure(
            RemoteFailureKind.rateLimited,
            installId: 'inst-1',
            sourceName: 'Zing',
            until: DateTime.fromMillisecondsSinceEpoch(h.now + 60000),
            pauseLength: const Duration(seconds: 60),
          );
          h.engine.failEveryRemoteLoad = true;
          await h.play();
          await h.settle();
          await h.settle();
          h.engine.failEveryRemoteLoad = false;
          // The local entry fades in: Next goes to the held install.
          await h.c.setRepeat(RepeatMode.all);
          await h.c.playEntry(h.c.queueState.items.last.entryId);
          await h.settle();
          h.engine.emit(EngineLoaded(h.loadedToken, _length));
          await h.settle();
          await h.c.pause();
          await h.settle();
          h.engine.holdSound = waiting;
          await h.c.play();
          await h.settle();
          if (!waiting) await ramp(300);
          expect(h.failureTicker.active, waiting ? 1 : 0);
          h.engine.commands.clear();
          await h.c.next();
          await h.settle();
          expect(calls(), contains('stop'));
          expect(volumes().last, 'volume:100');
          expect(
            calls().indexOf('volume:100'),
            greaterThan(calls().indexOf('stop')),
          );
          expectNoTimers();
        },
      );
    }
  });
}
