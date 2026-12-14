import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/domain/system_audio.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/play_intent.dart';
import 'package:kanaru/src/playback/domain/playback_settings.dart';
import 'package:kanaru/src/playback/domain/playback_views.dart';
import 'package:kanaru/src/playback/state/silence_pause.dart';
import 'package:logging/logging.dart';

import '../../support/fake_system_audio.dart';
import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

const _buds = SystemAudioOutput(
  kind: SystemAudioOutputKind.bluetooth,
  name: 'Buds',
);
const _car = SystemAudioOutput(
  kind: SystemAudioOutputKind.bluetooth,
  name: 'Car',
);
const _speaker = SystemAudioOutput(kind: SystemAudioOutputKind.speaker);
const _unnamed = SystemAudioOutput(kind: SystemAudioOutputKind.bluetooth);

class _OneShot implements Timer {
  _OneShot(this.at, this.callback);
  final int at;
  final void Function() callback;

  @override
  bool isActive = true;
  @override
  int tick = 0;
  @override
  void cancel() => isActive = false;

  void fire() {
    isActive = false;
    tick++;
    callback();
  }
}

void main() {
  late Harness h;
  late FakeSystemAudio audio;
  late SilencePause pause;
  late TransportView view;
  late bool enabled, own, allowed;
  late Duration? limit;
  late List<_OneShot> timers;
  late int now;
  late int settleMs;

  Future<void> make({
    SystemAudioOutput output = _buds,
    int level = 8,
    int ownLevel = 100,
    bool ownMode = false,
    bool available = true,
    bool remote = false,
    bool on = true,
    int fade = 0,
    int settle = 600,
  }) async {
    now = 0;
    timers = [];
    settleMs = settle;
    enabled = on;
    own = ownMode;
    allowed = true;
    limit = const Duration(minutes: 5);
    audio = FakeSystemAudio(output: output, index: level, available: available);
    h = await Harness.create(
      systemVolume: available,
      remoteTracks: remote ? 1 : 0,
      remote: remote ? FakeRemotePlayback() : null,
      prepare: (h) async {
        await h.settings.write(volumeSetting.key, ownLevel);
        await h.settings.write(ownVolumeSetting.key, own);
        await h.settings.write(fadeOutMsSetting.key, fade);
      },
    );
    addTearDown(h.close);
    h.c.transport.listen((t) => view = t);
    pause = SilencePause(
      controller: h.c,
      systemAudio: audio,
      enabled: () => enabled,
      ownCounts: () => own || !available,
      mayResume: () => allowed,
      limit: () => limit,
      settle: Duration(milliseconds: settle),
      timer: (delay, callback) {
        final t = _OneShot(now + delay.inMilliseconds, callback);
        timers.add(t);
        return t;
      },
    );
    addTearDown(pause.dispose);
    await h.settle();
    expect(audio.listenCalls, 0);
  }

  // Time for one-shot timers is independent of jumps in the wall clock.
  Future<void> pass(int ms, {bool busy = false}) async {
    await pumpEventQueue();
    final end = now + ms;
    while (true) {
      final due = timers.where((t) => t.isActive && t.at <= end).toList()
        ..sort((a, b) => a.at.compareTo(b.at));
      final next = due.firstOrNull;
      h.now += (next?.at ?? end) - now;
      now = next?.at ?? end;
      if (next == null) break;
      next.fire();
      await pumpEventQueue();
    }
    if (!busy) await h.settle();
  }

  Future<void> play() async {
    await h.play();
    await h.settle();
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
    await pass(settleMs);
    h.engine.commands.clear();
  }

  Future<void> level(int index) async {
    audio.external(index: index);
    await pass(settleMs);
  }

  Future<void> hold() async {
    await play();
    await level(0);
    expect(view.intent, PlayIntent.paused);
    expect(view.silenceHeld, isTrue);
    expect(h.engine.commands, ['pause']);
    h.engine.commands.clear();
  }

  void staysPaused() {
    expect(view.intent, PlayIntent.paused);
    expect(view.silenceHeld, isFalse);
    expect(h.engine.commands, isNot(contains('play')));
    expect(audio.activeListeners, 0);
  }

  group('system volume', () {
    setUp(make);

    test(
      'one subscription through a hold, resume and ordinary pause',
      () async {
        await hold();
        expect(audio.listenCalls, 1);
        expect(audio.activeListeners, 1);
        await level(8);
        expect(view.intent, PlayIntent.playing);
        expect(h.engine.commands, contains('play'));
        expect(view.silenceHeld, isFalse);
        expect(audio.listenCalls, 1);
        expect(timers.where((t) => t.isActive), isEmpty);
        await h.c.pause();
        await pass(0);
        expect(audio.activeListeners, 0);
      },
    );

    test('mute waits 600 ms and unmute resumes', () async {
      await play();
      await audio.setMuted(true);
      await pass(599);
      expect(h.engine.commands, isEmpty);
      await pass(1);
      expect(view.silenceHeld, isTrue);
      await audio.setMuted(false);
      await pass(600);
      expect(view.intent, PlayIntent.playing);
    });

    for (final output in [_speaker, _car]) {
      for (final levelFirst in [true, false]) {
        test(
          'H2: ${output.name ?? 'speaker'}, level first $levelFirst',
          () async {
            await hold();
            if (levelFirst) {
              audio.external(index: 10);
            } else {
              audio.switchOutput(output);
            }
            await pass(100);
            if (levelFirst) {
              audio.switchOutput(output, index: 10);
            } else {
              audio.external(index: 10);
            }
            await pass(500);
            expect(
              view.silenceHeld,
              isTrue,
              reason: 'second event restarted the wait',
            );
            expect(h.engine.commands, isEmpty);
            await pass(100);
            staysPaused();
          },
        );

        test(
          'new ${output.name ?? 'speaker'} at zero, level first $levelFirst',
          () async {
            await play();
            if (levelFirst) {
              audio.external(index: 0);
            } else {
              audio.switchOutput(output, index: 8);
            }
            await pass(100);
            if (levelFirst) {
              audio.switchOutput(output);
            } else {
              audio.external(index: 0);
            }
            await pass(600);
            expect(h.engine.commands, ['pause']);
            expect(view.silenceHeld, output != _speaker);
            await level(8);
            if (output == _speaker) {
              staysPaused();
            } else {
              expect(view.intent, PlayIntent.playing);
              expect(h.engine.commands, contains('play'));
            }
          },
        );
      }

      for (final ms in [0, 300, 700, 2000]) {
        test(
          'noisy at $ms ms with ${output.name ?? 'speaker'} at zero',
          () async {
            await play();
            if (ms == 0) await h.c.pause(immediate: true);
            audio.external(index: 0);
            await pass(100);
            audio.switchOutput(output);
            if (ms != 0) {
              await pass(ms - 100);
              if (ms >= 700) expect(view.silenceHeld, output != _speaker);
              await h.c.pause(immediate: true);
            }
            await pass(700);
            expect(h.engine.commands, ['pause']);
            await level(8);
            staysPaused();
          },
        );
      }
    }

    test('noisy after the level but before the route wins', () async {
      await play();
      audio.external(index: 0);
      await pass(300);
      await h.c.pause(immediate: true);
      audio.switchOutput(_speaker);
      await pass(600);
      await level(8);
      staysPaused();
    });

    test('false zero for 300 ms during a route change never pauses', () async {
      await play();
      audio.external(index: 0);
      await pass(300);
      audio.switchOutput(_car, index: 8);
      await pass(600);
      expect(h.engine.commands, isEmpty);
      expect(view.intent, PlayIntent.playing);
    });

    test('held on A, B at zero settles, raising B cannot play', () async {
      await hold();
      audio.switchOutput(_car);
      await pass(600);
      staysPaused();
      await level(8);
      staysPaused();
    });

    test('a missing name does not hide a later change to B', () async {
      await hold();
      audio.switchOutput(_unnamed);
      await pass(600);
      expect(view.silenceHeld, isTrue);
      audio.switchOutput(_car, index: 8);
      await pass(600);
      staysPaused();
    });

    test('a name lost on a raise is unsafe to resume', () async {
      await hold();
      audio.switchOutput(_unnamed, index: 8);
      await pass(600);
      staysPaused();
    });

    test('Play at zero clears the hold, raising is a no-op', () async {
      await hold();
      await h.c.play();
      await h.settle();
      expect(view.silenceHeld, isFalse);
      h.engine.commands.clear();
      await level(8);
      expect(view.intent, PlayIntent.playing);
      expect(h.engine.commands, isEmpty);
    });

    test(
      'Play before the new zero arrives uses the first settled state',
      () async {
        await h.play();
        await pass(300);
        audio.switchOutput(_car);
        await pass(600);
        expect(view.intent, PlayIntent.playing);
        expect(h.engine.commands, isNot(contains('pause')));
      },
    );

    test('an interruption while held clears the hold', () async {
      await hold();
      await h.c.pause(immediate: true);
      await level(6);
      staysPaused();
    });

    test(
      'interruption first, its Play at zero starts a new baseline',
      () async {
        await play();
        await h.c.pause(immediate: true);
        await level(0);
        staysPaused();
        await h.c.play();
        await pass(600);
        expect(view.intent, PlayIntent.playing);
        expect(view.silenceHeld, isFalse);
        expect(h.engine.commands.where((c) => c == 'pause'), hasLength(1));
      },
    );

    test('a queue addition keeps the hold', () async {
      await hold();
      await h.c.enqueue([h.tracks.last]);
      await h.settle();
      expect(view.silenceHeld, isTrue);
      await level(4);
      expect(view.intent, PlayIntent.playing);
    });
  });

  test(
    'app starts on unnamed output at zero, name arrives after Play',
    () async {
      await make(output: _unnamed, level: 0);
      await play();
      audio.switchOutput(_buds);
      await pass(600);
      expect(view.intent, PlayIntent.playing);
      expect(h.engine.commands, isEmpty);
    },
  );

  test('same speaker brought to zero holds and resumes', () async {
    await make(output: _speaker);
    await hold();
    await level(1);
    expect(view.intent, PlayIntent.playing);
  });

  test('saved own zero plays on, later zero and raise act at once', () async {
    await make(available: false, ownLevel: 0);
    await play();
    expect(view.volume, 0);
    expect(view.intent, PlayIntent.playing);
    await h.c.setVolume(50);
    await h.settle();
    expect(h.engine.commands, isNot(contains('play')));
    await h.c.toggleMute();
    await h.settle();
    expect(view.silenceHeld, isTrue);
    await h.c.toggleMute();
    await h.settle();
    expect(view.intent, PlayIntent.playing);
    expect(audio.listenCalls, 0);
  });

  for (final ownFirst in [true, false]) {
    test('both must rise, own first $ownFirst', () async {
      await make(ownMode: true);
      await play();
      Future<void> change(bool app, int n) async {
        if (app) {
          await h.c.setVolume(n);
          await h.settle();
        } else {
          await level(n);
        }
      }

      await change(ownFirst, 0);
      expect(view.silenceHeld, isTrue);
      await change(!ownFirst, 0);
      await change(ownFirst, 8);
      expect(view.silenceHeld, isTrue);
      await change(!ownFirst, 8);
      expect(view.intent, PlayIntent.playing);
    });

    test('switch own mode from $ownFirst during silent playback', () async {
      await make(ownMode: ownFirst, ownLevel: 0, level: 0);
      await play();
      own = !own;
      pause.settingsChanged();
      await h.c.setOwnVolume(own);
      await pass(600);
      expect(view.intent, PlayIntent.playing);
      expect(h.engine.commands, isNot(contains('pause')));
    });

    test('switch own mode from $ownFirst drops a hold', () async {
      await make(ownMode: ownFirst);
      await hold();
      own = !own;
      pause.settingsChanged();
      await h.c.setOwnVolume(own);
      await level(8);
      staysPaused();
    });
  }

  test('after an own-mode switch the system can still be silent', () async {
    await make(level: 0);
    await play();
    own = true;
    pause.settingsChanged();
    await h.c.setOwnVolume(true);
    await h.c.setVolume(0);
    await h.settle();
    expect(view.intent, PlayIntent.playing);
    expect(h.engine.commands, isNot(contains('pause')));
  });

  test('system mode ignores the own level', () async {
    await make();
    await play();
    await h.c.setVolume(0);
    await pass(600);
    expect(view.intent, PlayIntent.playing);
    await level(0);
    expect(view.silenceHeld, isTrue);
    await level(1);
    expect(view.intent, PlayIntent.playing);
  });

  group('lifecycle and limits', () {
    setUp(make);

    test('H3: hidden raise drops the hold without play or focus', () async {
      expect(backgroundResumeFor, Duration.zero);
      await hold();
      final requests = h.focus.activations;
      final logs = <String>[];
      final sub = Logger.root.onRecord
          .where((r) => r.loggerName == 'SilencePause')
          .listen((r) => logs.add(r.message));
      addTearDown(sub.cancel);
      allowed = false;
      pause.appShown(false);
      await level(10);
      staysPaused();
      expect(h.focus.activations, requests);
      expect(h.engine.commands, isEmpty);
      expect(logs.single, isNot(contains(_buds.name!)));
    });

    test('H3: visible throughout resumes', () async {
      pause.appShown(true);
      await hold();
      await level(10);
      expect(view.intent, PlayIntent.playing);
      expect(h.engine.commands, contains('play'));
    });

    test(
      'K5b: first audible reading after 15 minutes hidden drops the hold',
      () async {
        limit = null;
        await hold();
        pause.appShown(false);
        await pass(900000);
        audio.external(index: 8);
        pause.appShown(true);
        pause.appShown(true);
        await pass(600);
        staysPaused();
      },
    );

    test('K5b: still silent on return keeps waiting', () async {
      await hold();
      pause.appShown(false);
      pause.appShown(true);
      audio.external(muted: true);
      await pass(600);
      expect(view.silenceHeld, isTrue);
      audio.external(index: 8, muted: false);
      await pass(600);
      expect(view.intent, PlayIntent.playing);
    });

    test(
      'K5b: back on screen with nothing changed, a later raise resumes',
      () async {
        await hold();
        pause.appShown(false);
        pause.appShown(true);
        await pass(1200);
        await level(8);
        expect(view.intent, PlayIntent.playing);
      },
    );

    test('expiry drops the listener even without a raise', () async {
      await hold();
      await pass(299999);
      expect(view.silenceHeld, isTrue);
      await pass(1);
      staysPaused();
      await level(1);
      staysPaused();
    });

    test('a raise settled just inside the limit resumes', () async {
      await hold();
      await pass(299399);
      await level(1);
      expect(view.intent, PlayIntent.playing);
    });

    test(
      'wall clock jumped ahead, just past the limit before the timer',
      () async {
        await hold();
        h.now += 299401;
        await level(1);
        staysPaused();
      },
    );

    test('a shorter limit counts from the original pause', () async {
      await hold();
      await pass(50000);
      limit = const Duration(minutes: 1);
      pause.settingsChanged();
      await pass(9999);
      expect(view.silenceHeld, isTrue);
      await pass(1);
      staysPaused();
    });

    test('Never pauses without a hold', () async {
      limit = Duration.zero;
      await play();
      await level(0);
      staysPaused();
      await level(8);
      staysPaused();
    });

    test('Always cancels the timer and allows a late raise', () async {
      await hold();
      limit = null;
      pause.settingsChanged();
      expect(timers.where((t) => t.isActive), isEmpty);
      await pass(86400000);
      await level(8);
      expect(view.intent, PlayIntent.playing);
    });

    test('switching off while held forgets the pause', () async {
      await hold();
      enabled = false;
      pause.settingsChanged();
      await level(10);
      staysPaused();
      expect(timers.where((t) => t.isActive), isEmpty);
    });

    test('dispose cancels both timers and ignores subsequent events', () async {
      await hold();
      audio.external(index: 8);
      await pass(300);
      expect(timers.where((t) => t.isActive), hasLength(2));
      pause.dispose();
      pause.settingsChanged();
      pause.appShown(true);
      expect(timers.where((t) => t.isActive), isEmpty);
      await pass(400000);
      expect(audio.activeListeners, 0);
      expect(view.silenceHeld, isTrue);
      expect(h.engine.commands, isEmpty);
      await h.c.play();
      await h.c.setVolume(0);
      await pass(600);
      expect(view.intent, PlayIntent.playing);
      expect(audio.listenCalls, 1);
    });
  });

  test('disabled during playback, enabling at zero starts from zero', () async {
    await make(on: false);
    await play();
    await level(0);
    expect(audio.listenCalls, 0);
    enabled = true;
    pause.settingsChanged();
    await pass(600);
    expect(audio.listenCalls, 1);
    expect(view.intent, PlayIntent.playing);
    await level(4);
    await level(0);
    expect(view.silenceHeld, isTrue);
  });

  test(
    'a busy load sees a settled zero and raise before publishing the hold',
    () async {
      await make(settle: 50);
      final gate = Completer<void>();
      final states = <TransportView>[];
      h.c.transport.listen(states.add);
      h.engine.loadGate = gate.future;
      await h.play();
      try {
        await pass(50, busy: true);
        expect(h.engine.commands, contains('load'));
        audio.external(index: 0);
        await pass(50, busy: true);
        audio.external(index: 1);
        await pass(100, busy: true);
        expect(view.intent, PlayIntent.playing);
        expect(view.silenceHeld, isFalse);
      } finally {
        gate.complete();
      }
      await h.settle();
      expect(states.where((t) => t.silenceHeld), hasLength(1));
      expect(view.intent, PlayIntent.playing);
      expect(view.silenceHeld, isFalse);
    },
  );

  test('zero stops a remote load and a raise loads it again', () async {
    await make(remote: true);
    h.engine.holdSound = true;
    await h.play();
    await pass(600);
    await level(0);
    expect(view.silenceHeld, isTrue);
    final loads = h.engine.loads.length;
    h.engine.holdSound = false;
    await level(1);
    expect(h.engine.loads.length, greaterThan(loads));
    expect(view.intent, PlayIntent.playing);
  });

  test('sleep fade reaches engine zero without a silence pause', () async {
    await make(ownMode: true);
    await play();
    await h.c.fadeOutForSleep(const Duration(seconds: 10));
    h.now += 10000;
    h.ticker.fire();
    await h.settle();
    expect(h.engine.commands, contains('volume:0'));
    expect(view.intent, PlayIntent.playing);
    expect(view.volume, 100);
    expect(view.silenceHeld, isFalse);
  });

  test('volume zero during a pause fade creates no hold', () async {
    await make(fade: 1000);
    await play();
    await h.c.pause();
    await h.settle();
    await level(0);
    await level(8);
    staysPaused();
  });
}
