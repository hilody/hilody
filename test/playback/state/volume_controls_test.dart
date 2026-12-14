import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/platform/domain/system_audio.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/platform/state/system_audio_provider.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/play_intent.dart';
import 'package:kanaru/src/playback/domain/playback_settings.dart';
import 'package:kanaru/src/playback/state/audio_engine_provider.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/state/playback_settings_providers.dart';
import 'package:kanaru/src/playback/state/sleep_ticker_provider.dart';
import 'package:kanaru/src/playback/state/system_audio_state_provider.dart';
import 'package:kanaru/src/playback/state/volume_controls.dart';

import '../../support/fake_system_audio.dart';
import '../support/controller_harness.dart';

const _headphones = SystemAudioOutput(
  kind: SystemAudioOutputKind.bluetooth,
  name: 'Buds',
);

/// A facade on a real controller (fake engine) and a fake phone volume.
class _World {
  _World(this.h, this.audio, this.container);

  final Harness h;
  final FakeSystemAudio audio;
  final ProviderContainer container;
  ProviderSubscription<VolumeView>? _watch;

  /// Every view a watcher was given, in order.
  final seen = <VolumeView>[];
  var playersCreated = 0;

  VolumeControls get controls =>
      container.read(volumeControlsProvider.notifier);

  /// Starts watching the view, as a widget does.
  void watch() {
    _watch ??= container.listen(volumeViewProvider, (_, v) => seen.add(v));
  }

  void unwatch() {
    _watch?.close();
    _watch = null;
  }

  VolumeView get view => _watch!.read();

  /// Lets events and the controller's chain finish.
  Future<void> pump() async {
    await spin();
    await h.settle();
  }

  /// Lets events through without waiting for the controller's chain.
  Future<void> spin() => pumpEventQueue(times: 20);

  int get appVolume => container.read(volumeSettingProvider);

  VolumeControlsState get facade => container.read(volumeControlsProvider);

  /// Playing, with the engine's volume call held until the returned
  /// completer fires: the controller's chain is busy meanwhile.
  Future<Completer<void>> busyPlayer() async {
    container.read(playerControllerProvider);
    await h.play();
    await h.settle();
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
    await h.settle();
    final gate = Completer<void>();
    h.engine.volumeGate = gate.future;
    return gate;
  }
}

Future<_World> _world({
  FakeSystemAudio? audio,
  bool ownVolume = false,
  bool watch = true,
  Future<void> Function(Harness h)? prepare,
}) async {
  final fake = audio ?? FakeSystemAudio();
  final h = await Harness.create(
    systemVolume: fake.available,
    prepare: prepare,
  );
  if (ownVolume) await h.settings.write(ownVolumeSetting.key, true);
  late final _World w;
  final container = ProviderContainer(
    overrides: [
      settingsStoreProvider.overrideWithValue(h.settings),
      systemAudioProvider.overrideWithValue(fake),
      playerControllerProvider.overrideWith((ref) {
        w.playersCreated++;
        return h.c;
      }),
    ],
  );
  w = _World(h, fake, container);
  addTearDown(() async {
    w.unwatch();
    container.dispose();
    await h.close();
  });
  if (watch) {
    w.watch();
    await w.pump();
  }
  return w;
}

void main() {
  group('system mode view', () {
    test('level, range and slider come from the system state', () async {
      final w = await _world(audio: FakeSystemAudio(index: 8, max: 15));
      expect(w.view.mode, VolumeMode.system);
      expect(w.view.value, 8);
      expect([w.view.min, w.view.max, w.view.divisions], [0, 15, 15]);
      expect(w.view.percent, 53, reason: '8 of 15, rounded');
      expect(w.view.muted, isFalse);
      expect(w.view.enabled, isTrue);
      expect(w.view.stepFrom, isNull);
    });

    test('a 0-150 range: 150 divisions, step 8, percent of the top', () async {
      final w = await _world(audio: FakeSystemAudio(index: 75, max: 150));
      expect(w.view.divisions, 150);
      expect(w.view.step, 8, reason: 'round(7.5)');
      expect(w.view.percent, 50);
      await w.controls.stepBy(1);
      expect(w.audio.calls, ['set:83'], reason: 'a level, not a native step');
    });

    test(
      'a minimum above 0: divisions count from it, muted reads it',
      () async {
        final w = await _world(
          audio: FakeSystemAudio(index: 9, min: 3, max: 15),
        );
        expect([w.view.min, w.view.max, w.view.divisions], [3, 15, 12]);
        await w.controls.toggleMute();
        await w.pump();
        expect(w.view.muted, isTrue);
        expect(w.view.value, 3);
        await w.controls.toggleMute();
        await w.pump();
        expect(w.audio.calls, ['mute', 'unmute']);
        expect(w.view.value, 9);
        expect(w.view.muted, isFalse);
      },
    );

    test('a step is 5 % of the range, at least one index', () async {
      final big = await _world(audio: FakeSystemAudio(index: 50, max: 100));
      expect(big.view.step, 5);
      await big.controls.stepBy(1);
      await big.controls.stepBy(-1);
      expect(big.audio.calls, ['set:55', 'set:50']);
      final small = await _world(audio: FakeSystemAudio(index: 8, max: 15));
      expect(small.view.step, 1);
      await small.controls.stepBy(-1);
      expect(small.audio.calls, ['set:7']);
    });

    test('a fixed-volume output is locked and writes nothing', () async {
      final w = await _world(audio: FakeSystemAudio(fixed: true));
      expect(w.view.enabled, isFalse);
      await w.controls.set(3);
      await w.controls.toggleMute();
      await w.controls.stepBy(1);
      expect(w.audio.calls, isEmpty);
    });

    test(
      'before the first state: locked, level unknown, nothing claimed',
      () async {
        final w = await _world(watch: false);
        w.watch();
        expect(w.view.enabled, isFalse);
        expect(w.view.known, isFalse);
        expect(w.view.muted, isFalse);
        await w.pump();
        expect(w.view.enabled, isTrue);
        expect(w.view.known, isTrue);
      },
    );

    test(
      'a device that reports its level while muted gives it to the drag',
      () async {
        final w = await _world(
          audio: FakeSystemAudio(
            index: 9,
            muted: true,
            mutedReportsLevel: true,
          ),
        );
        expect(w.view.muted, isTrue);
        expect(w.view.stepFrom, 9);
      },
    );
  });

  group('system mode commands', () {
    test('mute then unmute returns to the same level', () async {
      final w = await _world();
      await w.controls.toggleMute();
      await w.pump();
      expect(w.audio.calls, ['mute']);
      expect(w.view.muted, isTrue);
      expect(w.view.value, 0, reason: 'a muted stream reads its minimum');
      expect(w.view.stepFrom, 8, reason: 'a muted drag counts from 8');
      await w.controls.toggleMute();
      await w.pump();
      expect(w.audio.calls, ['mute', 'unmute']);
      expect(w.view.value, 8);
      expect(w.view.muted, isFalse);
    });

    test('a level dragged to 0 comes back to the level before', () async {
      final w = await _world();
      await w.controls.set(0);
      await w.pump();
      expect(w.view.muted, isTrue);
      await w.controls.toggleMute();
      await w.pump();
      expect(w.audio.calls, ['set:0', 'unmute', 'set:8']);
      expect(w.view.value, 8);
    });

    test(
      'with no level remembered, unmuting that stays at 0 goes to a third',
      () async {
        final w = await _world(audio: FakeSystemAudio(index: 0, max: 15));
        expect(w.view.muted, isTrue, reason: 'level 0 counts as muted');
        expect(w.view.stepFrom, 5, reason: 'a third of 15');
        await w.controls.toggleMute();
        await w.pump();
        expect(w.audio.calls, ['unmute', 'set:5']);
        expect(w.view.value, 5);
      },
    );

    test('a third of a tiny range is at least 1', () async {
      final w = await _world(audio: FakeSystemAudio(index: 0, max: 2));
      await w.controls.toggleMute();
      await w.pump();
      expect(w.audio.calls, ['unmute', 'set:1']);
    });

    test('muted at 80, one step up gives 85, shown at once', () async {
      final w = await _world(audio: FakeSystemAudio(index: 80, max: 100));
      await w.controls.toggleMute();
      await w.pump();
      expect(w.view.muted, isTrue);
      expect(w.view.stepFrom, 80);
      final done = w.controls.stepBy(1);
      expect(w.view.value, 85);
      expect(w.view.muted, isFalse);
      await done;
      await w.pump();
      expect(w.audio.calls, ['mute', 'set:85']);
      expect(w.view.value, 85);
    });

    test(
      'a step up from a level dragged to 0 shows and sends the same',
      () async {
        final w = await _world();
        await w.controls.set(0);
        await w.pump();
        final done = w.controls.stepBy(1);
        expect(w.view.value, 9, reason: 'counted from the level before');
        await done;
        await w.pump();
        expect(w.audio.calls, ['set:0', 'set:9']);
        expect(w.view.value, 9);
      },
    );

    test('a level is shown at once and the system has the last say', () async {
      final w = await _world(audio: FakeSystemAudio()..cap = 10);
      final done = w.controls.set(14);
      expect(w.view.value, 14, reason: 'wanted value while the call runs');
      await done;
      await w.pump();
      expect(w.view.value, 10, reason: 'the system capped it');
    });

    test('a late event during a call never moves the slider back', () async {
      final w = await _world();
      w.audio.hold();
      final done = w.controls.set(12);
      await w.pump();
      w.seen.clear();
      w.audio.external(index: 3);
      await w.pump();
      expect(w.view.value, 12, reason: 'the older level is ignored');
      w.audio.release();
      await done;
      await w.pump();
      expect(w.view.value, 12);
      expect(w.seen.map((v) => v.value), everyElement(12));
    });

    test('an event with nothing under way is shown', () async {
      final w = await _world();
      w.audio.external(index: 3);
      await w.pump();
      expect(w.view.value, 3);
    });

    test('one call at a time: the last write wins', () async {
      final w = await _world();
      w.audio.hold();
      final first = w.controls.set(1);
      await w.pump();
      unawaited(w.controls.set(2));
      unawaited(w.controls.set(3));
      final last = w.controls.set(4);
      await w.spin();
      expect(w.audio.calls, ['set:1'], reason: 'one call in flight');
      expect(w.view.value, 4);
      w.audio.release();
      await Future.wait([first, last]);
      await w.pump();
      expect(w.audio.calls, ['set:1', 'set:4']);
      expect(w.view.value, 4);
    });

    test('steps that wait count from the level shown', () async {
      final w = await _world(audio: FakeSystemAudio(index: 5, max: 15));
      w.audio.hold();
      final first = w.controls.stepBy(1);
      await w.pump();
      unawaited(w.controls.stepBy(1));
      final last = w.controls.stepBy(1);
      await w.spin();
      expect(w.view.value, 8, reason: 'three steps from 5, shown at once');
      w.audio.release();
      await Future.wait([first, last]);
      await w.pump();
      expect(w.audio.calls, ['set:6', 'set:8']);
      expect(w.view.value, 8);
    });

    test('steps past the end stay inside the range', () async {
      final w = await _world(audio: FakeSystemAudio(index: 14, max: 15));
      w.audio.hold();
      final first = w.controls.stepBy(1);
      await w.pump();
      unawaited(w.controls.stepBy(1));
      unawaited(w.controls.stepBy(1));
      final last = w.controls.stepBy(-1);
      await w.spin();
      expect(w.view.value, 14);
      w.audio.release();
      await Future.wait([first, last]);
      await w.pump();
      expect(w.audio.calls, ['set:15', 'set:14']);
      expect(w.view.value, 14);
    });

    test('a call that fails: the view shows the last known state', () async {
      final w = await _world();
      w.audio.failures = 1;
      final done = w.controls.set(12);
      expect(w.view.value, 12);
      await done;
      await w.pump();
      expect(w.audio.calls, ['set:12']);
      expect(w.view.value, 8);
    });

    test(
      'a call that answers nothing: the view shows the last known state',
      () async {
        final w = await _world();
        w.audio
          ..failures = 1
          ..failAnswersNull = true;
        await w.controls.toggleMute();
        await w.pump();
        expect(w.view.muted, isFalse);
        expect(w.view.value, 8);
      },
    );
  });

  group('system mode queue', () {
    test('an answer never puts back the old level over a newer one', () async {
      final w = await _world(audio: FakeSystemAudio(index: 0, max: 15));
      w.audio.hold();
      final unmute = w.controls.toggleMute();
      await w.pump();
      final drag = w.controls.set(3);
      await w.spin();
      w.seen.clear();
      // The answer to the unmute comes; the queued level waits on a held call.
      w.audio.release();
      w.audio.hold();
      await w.spin();
      expect(
        w.view.value,
        3,
        reason: 'not the unmute follow-up, not the old 0',
      );
      w.audio.release();
      await Future.wait([unmute, drag]);
      await w.pump();
      expect(w.audio.calls, ['unmute', 'set:3']);
      expect(w.view.value, 3);
      expect(w.seen.map((v) => v.value), everyElement(3));
    });

    test('a mute keeps the level that was waiting', () async {
      final w = await _world();
      w.audio.hold();
      final a = w.controls.set(5);
      await w.pump();
      unawaited(w.controls.set(12));
      final mute = w.controls.toggleMute();
      await w.spin();
      expect(
        w.view.stepFrom,
        12,
        reason: 'the level on screen before the mute',
      );
      w.audio.release();
      await Future.wait([a, mute]);
      await w.pump();
      await w.controls.toggleMute();
      await w.pump();
      expect(w.audio.calls, ['set:5', 'set:12', 'mute', 'unmute']);
      expect(w.view.value, 12);
    });

    test('a level in flight is the level a mute remembers', () async {
      final w = await _world();
      w.audio.hold();
      final a = w.controls.set(14);
      await w.pump();
      final mute = w.controls.toggleMute();
      await w.spin();
      expect(w.view.stepFrom, 14);
      w.audio.release();
      await Future.wait([a, mute]);
      await w.pump();
      await w.controls.toggleMute();
      await w.pump();
      expect(w.view.value, 14);
    });

    test(
      'another output forgets the level and drops the wanted value',
      () async {
        final w = await _world(audio: FakeSystemAudio(index: 14));
        await w.controls.toggleMute();
        await w.pump();
        expect(w.view.stepFrom, 14);
        w.audio.switchOutput(_headphones, index: 0);
        await w.pump();
        expect(w.view.stepFrom, 5, reason: 'a third, not the speaker level');
        await w.controls.toggleMute();
        await w.pump();
        expect(w.audio.calls, ['mute', 'unmute', 'set:5']);
      },
    );

    test('another range forgets the level too', () async {
      final w = await _world(audio: FakeSystemAudio(index: 14));
      await w.controls.toggleMute();
      await w.pump();
      w.audio.switchOutput(_headphones, index: 0, max: 150);
      await w.pump();
      expect(w.view.stepFrom, 50);
    });

    test('an output change during a call drops the wanted level', () async {
      final w = await _world();
      w.audio.hold();
      final done = w.controls.set(12);
      await w.pump();
      w.audio.switchOutput(_headphones, index: 2);
      await w.pump();
      expect(w.view.value, 2);
      w.audio.release();
      await done;
    });

    test('an output that was left brings its own level back', () async {
      final w = await _world(audio: FakeSystemAudio(index: 12));
      w.audio.switchOutput(_headphones, index: 3);
      await w.pump();
      expect(w.view.value, 3);
      w.audio.switchOutput(
        const SystemAudioOutput(kind: SystemAudioOutputKind.speaker),
      );
      await w.pump();
      expect(w.view.value, 12);
    });
  });

  group('listening and lifecycle', () {
    test('the state is dropped when the last watcher leaves', () async {
      final w = await _world();
      expect(w.audio.activeListeners, 1);
      expect(w.facade.system, isNotNull);
      w.unwatch();
      await w.pump();
      expect(w.audio.activeListeners, 0);
      expect(w.facade.system, isNull);
    });

    test('a command with nothing watching reads a state first', () async {
      final w = await _world(watch: false);
      await w.controls.set(5);
      await w.pump();
      expect(w.audio.calls, ['set:5']);
      expect(w.audio.activeListeners, 0);
      expect(w.facade.system, isNull, reason: 'dropped again');
      await w.controls.stepBy(1);
      await w.pump();
      expect(w.audio.calls, ['set:5', 'set:6'], reason: 'from the new state');
    });

    test('with no state to read, one bare native call is made', () async {
      volumeStateReadLimit = const Duration(milliseconds: 20);
      addTearDown(
        () => volumeStateReadLimit = const Duration(milliseconds: 500),
      );
      final w = await _world(
        audio: FakeSystemAudio(silent: true),
        watch: false,
      );
      await w.controls.stepBy(1);
      await w.controls.toggleMute();
      await w.controls.set(4);
      expect(w.audio.calls, ['step:1', 'mute', 'set:4']);
    });

    test('a level seen with the sound on is forgotten when the last '
        'listener leaves', () async {
      final w = await _world();
      w.unwatch();
      await w.pump();
      // Lowered and muted by the phone while nobody watched.
      w.audio.external(index: 3, muted: true);
      w.watch();
      await w.pump();
      expect(w.view.muted, isTrue);
      expect(w.view.stepFrom, 5, reason: 'a third of the range, not 8');
      await w.controls.stepBy(1);
      await w.pump();
      expect(w.audio.calls, ['set:6'], reason: 'never the old loud level');
    });

    test(
      'a mute made while watched keeps its level over the leaving',
      () async {
        final w = await _world();
        await w.controls.toggleMute();
        await w.pump();
        w.unwatch();
        await w.pump();
        w.audio.external(index: 0, muted: true);
        w.watch();
        await w.pump();
        expect(w.view.value, 0);
        expect(w.view.stepFrom, 8);
        await w.controls.toggleMute();
        await w.pump();
        expect(w.audio.calls.last, 'set:8');
      },
    );

    test(
      'the native side listens only while a view or the sheet watches',
      () async {
        final w = await _world(watch: false);
        expect(w.audio.activeListeners, 0);
        w.watch();
        await w.pump();
        expect(w.audio.activeListeners, 1);
        final sheet = w.container.listen(systemAudioStateProvider, (_, _) {});
        w.unwatch();
        await w.pump();
        expect(w.audio.activeListeners, 1, reason: 'the sheet still listens');
        sheet.close();
        await w.pump();
        expect(w.audio.activeListeners, 0);
      },
    );

    test(
      'a view that starts after the sheet takes the state the sheet holds',
      () async {
        final w = await _world(watch: false);
        final sheet = w.container.listen(systemAudioStateProvider, (_, _) {});
        addTearDown(sheet.close);
        await w.pump();
        w.watch();
        await w.spin();
        expect(w.view.known, isTrue);
        expect(w.view.value, 8);
        expect(w.audio.activeListeners, 1);
      },
    );

    test('the sheet read works in app mode too', () async {
      final w = await _world(ownVolume: true, watch: false);
      final sheet = w.container.listen(systemAudioStateProvider, (_, _) {});
      addTearDown(sheet.close);
      await w.pump();
      expect(sheet.read().value?.index, 8);
      expect(w.audio.activeListeners, 1);
    });

    test('own volume on and off while watched switches the mode', () async {
      final w = await _world();
      expect(w.view.mode, VolumeMode.system);
      expect(w.audio.activeListeners, 1);
      await w.container.read(ownVolumeSettingProvider.notifier).set(true);
      await w.pump();
      expect(w.view.mode, VolumeMode.app);
      expect(w.audio.activeListeners, 0);
      await w.controls.set(30);
      await w.pump();
      expect(w.audio.calls, isEmpty, reason: 'the phone is left alone');
      expect(w.appVolume, 30);
      await w.container.read(ownVolumeSettingProvider.notifier).set(false);
      await w.pump();
      expect(w.view.mode, VolumeMode.system);
      expect(w.audio.activeListeners, 1);
      expect(w.view.value, 8);
    });

    test(
      'a system write in flight never shows its scale in app mode',
      () async {
        final w = await _world(audio: FakeSystemAudio(index: 0, max: 15));
        await w.h.settings.write(volumeSetting.key, 70);
        w.audio.hold();
        final unmute = w.controls.toggleMute();
        await w.spin();
        w.seen.clear();
        await w.container.read(ownVolumeSettingProvider.notifier).set(true);
        await w.spin();
        w.audio.release();
        await unmute;
        await w.pump();
        expect(w.view.mode, VolumeMode.app);
        expect(w.view.value, 70);
        expect(w.seen.map((v) => v.value), everyElement(70));
      },
    );

    test('an app level wanted survives a system write that ends', () async {
      final w = await _world(audio: FakeSystemAudio(index: 0, max: 15));
      await w.h.settings.write(volumeSetting.key, 70);
      w.audio.hold();
      final unmute = w.controls.toggleMute();
      await w.spin();
      await w.container.read(ownVolumeSettingProvider.notifier).set(true);
      await w.spin();
      final gate = await w.busyPlayer();
      // A command in front keeps the chain busy: 30 is only wanted, the
      // setting still says 70.
      final front = w.controls.set(70);
      await w.spin();
      final set30 = w.controls.set(30);
      await w.spin();
      w.seen.clear();
      w.audio.release();
      await unmute;
      await w.spin();
      expect(w.view.value, 30);
      expect(w.seen.map((v) => v.value), everyElement(30));
      gate.complete();
      await Future.wait([front, set30]);
    });

    test('commands are safe with nobody watching and after dispose', () async {
      final w = await _world(watch: false);
      final controls = w.controls;
      w.container.dispose();
      await controls.set(5);
      await controls.toggleMute();
      await controls.stepBy(-1);
      expect(w.audio.calls, isEmpty);
    });

    test('a write that ends after dispose does nothing', () async {
      final w = await _world();
      w.audio.hold();
      final done = w.controls.set(12);
      await w.pump();
      w.unwatch();
      w.container.dispose();
      w.audio.release();
      await done;
      expect(w.audio.calls, ['set:12']);
    });
  });

  group('sleep fade', () {
    Future<_World> fading() async {
      final w = await _world();
      w.container.read(playerControllerProvider);
      await w.h.play();
      await w.h.settle();
      w.h.engine.emit(
        EngineLoaded(w.h.loadedToken, const Duration(minutes: 3)),
      );
      await w.h.settle();
      await w.h.c.fadeOutForSleep(const Duration(seconds: 10));
      expect(w.h.ticker.active, 1);
      return w;
    }

    test('a system-mode command ends it', () async {
      for (final run in <Future<void> Function(_World)>[
        (w) => w.controls.set(5),
        (w) => w.controls.toggleMute(),
        (w) => w.controls.stepBy(1),
      ]) {
        final w = await fading();
        await run(w);
        await w.h.settle();
        expect(w.h.ticker.active, 0);
        expect(w.h.c.intent, PlayIntent.playing);
      }
    });

    test('a hardware key or system event does not', () async {
      final w = await fading();
      w.audio.external(index: 3);
      await w.pump();
      expect(w.view.value, 3);
      expect(w.h.ticker.active, 1);
    });

    test('no player yet: a command does not make one', () async {
      final w = await _world();
      await w.controls.set(5);
      await w.controls.toggleMute();
      expect(w.playersCreated, 0);
    });
  });

  group('app mode', () {
    Future<_World> app({int volume = 50}) async {
      final w = await _world(audio: FakeSystemAudio(available: false));
      await w.h.c.setVolume(volume);
      await w.pump();
      return w;
    }

    test('level and slider are the 0-100 setting', () async {
      final w = await app(volume: 40);
      expect(w.view.mode, VolumeMode.app);
      expect(w.view.value, 40);
      expect([w.view.min, w.view.max], [0, 100]);
      expect(w.view.divisions, isNull, reason: 'any whole level');
      expect(w.view.percent, 40);
      expect(w.view.step, 5);
      expect(w.view.enabled, isTrue);
      expect(w.audio.activeListeners, 0);
    });

    test('mute then unmute returns to the level', () async {
      final w = await app(volume: 40);
      await w.controls.toggleMute();
      await w.pump();
      expect(w.appVolume, 0);
      expect(w.view.muted, isTrue);
      expect(w.view.stepFrom, 40);
      await w.controls.toggleMute();
      await w.pump();
      expect(w.appVolume, 40);
      expect(w.view.muted, isFalse);
    });

    test(
      'with no level stored, a muted drag and a step count from 0',
      () async {
        final w = await _world(
          audio: FakeSystemAudio(available: false),
          prepare: (h) => h.settings.write(volumeSetting.key, 0),
        );
        expect(w.view.stepFrom, 0);
        await w.controls.stepBy(1);
        await w.pump();
        expect(w.appVolume, 5);
      },
    );

    test('muted at 80, one step up gives 85', () async {
      final w = await app(volume: 80);
      await w.controls.toggleMute();
      await w.pump();
      final done = w.controls.stepBy(1);
      expect(w.view.value, 85);
      await done;
      await w.pump();
      expect(w.appVolume, 85);
      expect(w.view.value, 85);
    });

    test(
      'muting behind a busy chain keeps the level for the next change',
      () async {
        final w = await app(volume: 40);
        final gate = await w.busyPlayer();
        // A command in front keeps the chain busy: the mute has not started,
        // so the setting for the level before a mute is not written yet.
        final front = w.controls.set(40);
        await w.spin();
        final mute = w.controls.toggleMute();
        await w.spin();
        expect(w.view.value, 0);
        expect(w.view.stepFrom, 40, reason: 'not 100, not 0');
        final step = w.controls.stepBy(1);
        await w.spin();
        expect(w.view.value, 45);
        gate.complete();
        await Future.wait([front, mute, step]);
        await w.pump();
        expect(w.appVolume, 45);
      },
    );

    test('five key steps from 50 give 75 whatever the delay', () async {
      final w = await app(volume: 50);
      final gate = await w.busyPlayer();
      final steps = [for (var i = 0; i < 5; i++) w.controls.stepBy(1)];
      await w.spin();
      expect(w.view.value, 75, reason: 'shown at once while the chain waits');
      await w.spin();
      expect(w.view.value, 75);
      gate.complete();
      await Future.wait(steps);
      await w.pump();
      expect(w.appVolume, 75);
      expect(w.view.value, 75);
    });

    test('the wanted value stays while commands are pending', () async {
      final w = await app(volume: 20);
      final gate = await w.busyPlayer();
      final a = w.controls.set(60);
      final b = w.controls.set(50);
      final c = w.controls.set(60);
      await w.spin();
      expect(w.appVolume, 60, reason: 'the first command wrote its level');
      w.seen.clear();
      // The first command ends; the second writes 50 and waits.
      final second = Completer<void>();
      gate.complete();
      w.h.engine.volumeGate = second.future;
      await w.spin();
      expect(w.appVolume, 50);
      expect(
        w.view.value,
        60,
        reason: 'the last level asked, not the real one',
      );
      expect(w.seen.map((v) => v.value), everyElement(60));
      second.complete();
      await Future.wait([a, b, c]);
      await w.pump();
      expect(w.appVolume, 60);
      expect(w.view.value, 60);
    });

    test('steps and levels are clamped to 0-100', () async {
      final w = await app(volume: 98);
      await w.controls.stepBy(1);
      await w.pump();
      expect(w.appVolume, 100);
      await w.controls.set(250);
      await w.pump();
      expect(w.appVolume, 100);
      await w.controls.set(-3);
      await w.pump();
      expect(w.appVolume, 0);
    });

    test('never locked, and the phone is never touched', () async {
      final w = await app();
      await w.controls.set(20);
      await w.controls.toggleMute();
      await w.controls.stepBy(1);
      await w.pump();
      expect(w.view.enabled, isTrue);
      expect(w.audio.calls, isEmpty);
    });

    test('the view shows the real level once it caught up', () async {
      final w = await app(volume: 50);
      await w.controls.set(60);
      await w.pump();
      await w.h.c.setVolume(10);
      await w.pump();
      expect(w.view.value, 10, reason: 'a change from elsewhere is shown');
    });

    test('with own volume on, Android follows the app level', () async {
      final w = await _world(ownVolume: true);
      expect(w.view.mode, VolumeMode.app);
      await w.controls.set(33);
      await w.pump();
      expect(w.appVolume, 33);
      expect(w.audio.calls, isEmpty);
    });
  });

  group('unmute and queue details', () {
    test('a minimum above 0: a mute at the minimum can be undone', () async {
      final w = await _world(audio: FakeSystemAudio(index: 3, min: 3, max: 15));
      await w.controls.toggleMute();
      await w.pump();
      expect(w.view.muted, isTrue);
      await w.controls.toggleMute();
      await w.pump();
      expect(w.audio.calls, ['mute', 'unmute']);
      expect(w.view.muted, isFalse);
      expect(w.view.value, 3);
    });

    test(
      'a waiting level and a mute: the level first, the newest mute',
      () async {
        final w = await _world();
        w.audio.hold();
        final first = w.controls.set(5);
        await w.pump();
        unawaited(w.controls.set(12));
        unawaited(w.controls.toggleMute());
        final unmute = w.controls.toggleMute();
        await w.spin();
        w.audio.release();
        await Future.wait([first, unmute]);
        await w.pump();
        expect(w.audio.calls, ['set:5', 'set:12', 'unmute']);
        expect(w.view.value, 12);
      },
    );

    test('a level after a waiting mute replaces both', () async {
      final w = await _world();
      w.audio.hold();
      final first = w.controls.set(5);
      await w.pump();
      unawaited(w.controls.set(12));
      unawaited(w.controls.toggleMute());
      final last = w.controls.set(9);
      await w.spin();
      w.audio.release();
      await Future.wait([first, last]);
      await w.pump();
      expect(w.audio.calls, ['set:5', 'set:9']);
    });

    test('another output drops the writes that wait for the old one', () async {
      final w = await _world(audio: FakeSystemAudio(index: 10));
      w.audio.hold();
      final first = w.controls.set(13);
      await w.pump();
      unawaited(w.controls.set(15));
      await w.spin();
      w.audio.switchOutput(
        const SystemAudioOutput(kind: SystemAudioOutputKind.speaker, name: 'x'),
        index: 2,
      );
      await w.spin();
      w.audio.release();
      await first;
      await w.pump();
      expect(w.audio.calls, ['set:13']);
    });

    test('another range drops the waiting writes too', () async {
      final w = await _world(audio: FakeSystemAudio(index: 10));
      w.audio.hold();
      final first = w.controls.set(13);
      await w.pump();
      unawaited(w.controls.set(15));
      await w.spin();
      // The same output: only the range changes.
      w.audio.switchOutput(
        const SystemAudioOutput(kind: SystemAudioOutputKind.speaker),
        index: 2,
        max: 150,
      );
      await w.spin();
      w.audio.release();
      await first;
      await w.pump();
      expect(w.audio.calls, ['set:13']);
    });

    test('another output keeps a waiting mute and drops the waiting '
        'level', () async {
      final w = await _world(audio: FakeSystemAudio(index: 10));
      w.audio.hold();
      final first = w.controls.set(13);
      await w.pump();
      unawaited(w.controls.set(15));
      final mute = w.controls.toggleMute();
      await w.spin();
      w.audio.switchOutput(_headphones, index: 2);
      await w.spin();
      expect(w.view.muted, isTrue, reason: 'the waiting mute still shows');
      w.audio.release();
      await Future.wait([first, mute]);
      await w.pump();
      expect(w.audio.calls, ['set:13', 'mute']);
    });

    test(
      'unmute finds the level the phone had, not an old one seen here',
      () async {
        final w = await _world(audio: FakeSystemAudio(index: 14));
        w.unwatch();
        await w.pump();
        w.audio.external(index: 3, muted: true);
        w.watch();
        await w.pump();
        await w.controls.toggleMute();
        await w.pump();
        expect(w.audio.calls, ['unmute']);
        expect(w.view.value, 3);
      },
    );

    test(
      'an unmute answer that still reads muted at 0 gets the level',
      () async {
        final w = await _world(
          audio: FakeSystemAudio(index: 0, unmuteAtZeroStaysMuted: true),
        );
        await w.controls.toggleMute();
        await w.pump();
        expect(w.audio.calls, ['unmute', 'set:5']);
        expect(w.view.value, 5);
      },
    );
  });

  group('reading a state', () {
    test('a read that times out leaves no listener', () async {
      volumeStateReadLimit = const Duration(milliseconds: 20);
      addTearDown(
        () => volumeStateReadLimit = const Duration(milliseconds: 500),
      );
      final w = await _world(
        audio: FakeSystemAudio(silent: true),
        watch: false,
      );
      await w.controls.stepBy(1);
      expect(w.audio.activeListeners, 0);
    });

    test('a dispose during the read leaves no listener', () async {
      volumeStateReadLimit = const Duration(seconds: 30);
      addTearDown(
        () => volumeStateReadLimit = const Duration(milliseconds: 500),
      );
      final w = await _world(
        audio: FakeSystemAudio(silent: true),
        watch: false,
      );
      final controls = w.controls;
      final done = controls.stepBy(1);
      await w.spin();
      expect(w.audio.activeListeners, 1);
      w.container.dispose();
      await done;
      expect(w.audio.activeListeners, 0);
      expect(w.audio.calls, isEmpty);
    });

    test('a switch to own volume during the read discards the read', () async {
      final w = await _world(watch: false);
      final done = w.controls.stepBy(1);
      await w.container.read(ownVolumeSettingProvider.notifier).set(true);
      await done;
      await w.pump();
      expect(w.facade.system, isNull);
      expect(w.audio.calls, isEmpty);
      await w.container.read(ownVolumeSettingProvider.notifier).set(false);
      await w.pump();
      w.audio.external(index: 11);
      await w.controls.stepBy(-1);
      await w.pump();
      expect(w.audio.calls, ['set:10'], reason: 'from the fresh state');
    });

    test('commands that come together share one read', () async {
      final w = await _world(audio: FakeSystemAudio(index: 5), watch: false);
      await Future.wait([
        w.controls.stepBy(1),
        w.controls.stepBy(1),
        w.controls.stepBy(1),
      ]);
      await w.pump();
      expect(w.audio.listenCalls, 1);
      expect(w.audio.calls.last, 'set:8');
    });

    test(
      'an error on the stream is logged and later events still arrive',
      () async {
        final w = await _world();
        w.audio.emitError(StateError('native'));
        await w.pump();
        w.audio.external(index: 4);
        await w.pump();
        expect(w.view.value, 4);
      },
    );

    test(
      'the writes that wait are dropped on a switch to own volume',
      () async {
        final w = await _world();
        w.audio.hold();
        final first = w.controls.set(5);
        await w.pump();
        unawaited(w.controls.set(12));
        await w.spin();
        await w.container.read(ownVolumeSettingProvider.notifier).set(true);
        await w.spin();
        w.audio.release();
        await first;
        await w.pump();
        expect(w.audio.calls, ['set:5']);
      },
    );
  });

  group('player wiring', () {
    // The real playerControllerProvider on the fake engine: the provider
    // itself decides whether the engine plays at 100.
    Future<List<String>> engineVolumes({
      required bool android,
      required bool ownVolume,
    }) async {
      final h = await Harness.create();
      await h.settings.write(volumeSetting.key, 40);
      if (ownVolume) await h.settings.write(ownVolumeSetting.key, true);
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(h.settings),
          appDatabaseProvider.overrideWithValue(h.db),
          audioEngineFactoryProvider.overrideWithValue(() => h.engine),
          sleepTickerProvider.overrideWithValue(h.ticker.call),
          systemAudioProvider.overrideWithValue(
            FakeSystemAudio(available: android),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await h.close();
      });
      final c = container.read(playerControllerProvider);
      await c.playTracks(h.tracks, startIndex: 0, context: ctx);
      await pumpEventQueue(times: 20);
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
      await pumpEventQueue(times: 20);
      return h.engine.commands.where((x) => x.startsWith('volume:')).toList();
    }

    test('real provider follows mute, resume limit and own mode without rebuilding', () async {
      final h = await Harness.create();
      final audio = FakeSystemAudio();
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(h.settings),
          appDatabaseProvider.overrideWithValue(h.db),
          audioEngineFactoryProvider.overrideWithValue(() => h.engine),
          sleepTickerProvider.overrideWithValue(h.ticker.call),
          systemAudioProvider.overrideWithValue(audio),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await pumpEventQueue();
        await h.close();
      });
      final c = container.read(playerControllerProvider);
      final controls = container.read(volumeControlsProvider.notifier);
      Future<void> flush() async {
        await pumpEventQueue();
        await c.settled();
      }

      await c.playTracks(h.tracks, context: ctx);
      await flush();
      expect(audio.listenCalls, 1);
      await c.setOwnVolume(true);
      await flush();
      await controls.toggleMute();
      await flush();
      expect((await c.transport.first).silenceHeld, isTrue);
      await controls.toggleMute();
      await flush();
      expect(c.intent, PlayIntent.playing);
      await controls.toggleMute();
      await flush();
      expect((await c.transport.first).silenceHeld, isTrue);
      await container.read(resumeAfterSilenceMinProvider.notifier).set(0);
      await flush();
      expect((await c.transport.first).silenceHeld, isFalse);
      expect(audio.activeListeners, 0);
      await controls.toggleMute();
      await flush();
      expect(c.intent, PlayIntent.paused);
      await c.play();
      await flush();
      expect(audio.activeListeners, 1);
      await container.read(pauseAtSilenceProvider.notifier).set(false);
      await flush();
      expect(audio.activeListeners, 0);
      expect(container.read(playerControllerProvider), same(c));
    });

    test('Android in system mode: engine at 100, stored level kept', () async {
      expect(
        (await engineVolumes(android: true, ownVolume: false)).last,
        'volume:100',
      );
    });

    test('Android with own volume on: engine at the app level', () async {
      expect(
        (await engineVolumes(android: true, ownVolume: true)).last,
        'volume:40',
      );
    });

    test('Linux and iOS: engine at the app level', () async {
      expect(
        (await engineVolumes(android: false, ownVolume: false)).last,
        'volume:40',
      );
    });
  });
}
