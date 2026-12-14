import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/platform/domain/setting.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/playback/domain/fade_lengths.dart';
import 'package:kanaru/src/playback/domain/playback_settings.dart';
import 'package:kanaru/src/playback/domain/repeat_mode.dart';
import 'package:kanaru/src/playback/domain/replay_gain.dart';
import 'package:kanaru/src/playback/domain/silence_resume_limits.dart';
import 'package:kanaru/src/playback/state/playback_settings_providers.dart';

import '../../support/memory_settings_store.dart';

T roundTrip<T>(Setting<T> s, T v) => s.decode(s.encode(v));

void main() {
  test('keys', () {
    expect(currentEntrySetting.key, 'playback.queue.current_entry');
    expect(positionMsSetting.key, 'playback.position_ms');
    expect(shuffleSetting.key, 'playback.shuffle');
    expect(repeatSetting.key, 'playback.repeat');
    expect(contextSetting.key, 'playback.context');
    expect(volumeSetting.key, 'playback.volume');
  });

  test('round trips', () {
    expect(roundTrip(currentEntrySetting, 42), 42);
    expect(roundTrip(currentEntrySetting, null), isNull);
    expect(roundTrip(positionMsSetting, 12345), 12345);
    expect(roundTrip(shuffleSetting, true), isTrue);
    for (final m in RepeatMode.values) {
      expect(roundTrip(repeatSetting, m), m);
    }
    expect(repeatSetting.encode(RepeatMode.one), 'one');
    expect(repeatSetting.encode(RepeatMode.allShuffled), 'allShuffled');
    for (final old in ['off', 'all', 'one']) {
      expect(repeatSetting.decode(old).name, old, reason: 'values kept');
    }
    expect(repeatCountSetting.key, 'playback.repeat_count');
    expect(roundTrip(repeatCountSetting, 7), 7);
    expect(repeatCountSetting.decode(400), maxRepeatTimes);
    expect(repeatCountSetting.decode(-2), 0);
    expect(() => repeatCountSetting.decode('3'), throwsFormatException);
    expect(roundTrip(volumeSetting, 35), 35);
    const ctx = PlayContext(PlayContextKind.folder, ref: 's:f', label: 'Rock');
    expect(roundTrip(contextSetting, ctx), ctx);
    expect(
      roundTrip(contextSetting, const PlayContext(PlayContextKind.songs)),
      const PlayContext(PlayContextKind.songs),
    );
    // A named queue and an online page (no library key) survive a restart.
    for (final c in const [
      PlayContext(PlayContextKind.queue, label: 'YouTube'),
      PlayContext(PlayContextKind.album, label: 'After Hours'),
    ]) {
      expect(roundTrip(contextSetting, c), c);
    }
    expect(roundTrip(contextSetting, null), isNull);
  });

  test('an unknown context kind reads as queue', () {
    final c = contextSetting.decode({
      'kind': 'podcast',
      'ref': 'x',
      'label': 'L',
    });
    // Neither the label nor the ref of a kind we cannot read is kept.
    expect(c, const PlayContext(PlayContextKind.queue));
  });

  test('bad values throw FormatException; out of range is clamped', () {
    expect(() => repeatSetting.decode('twice'), throwsFormatException);
    expect(() => repeatSetting.decode(3), throwsFormatException);
    expect(() => shuffleSetting.decode('yes'), throwsFormatException);
    expect(() => currentEntrySetting.decode('x'), throwsFormatException);
    expect(() => contextSetting.decode('x'), throwsFormatException);
    expect(
      () => contextSetting.decode({'kind': 'album', 'ref': 3}),
      throwsFormatException,
    );
    expect(volumeSetting.decode(250), 100);
    expect(volumeSetting.decode(-4), 0);
    expect(positionMsSetting.decode(-5), 0);
  });

  test(
    'providers read stored values and fall back to defaults on bad JSON',
    () async {
      final store = MemorySettingsStore();
      final c = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(c.dispose);
      expect(c.read(shuffleSettingProvider), isFalse);
      expect(c.read(repeatSettingProvider), RepeatMode.off);
      expect(c.read(volumeSettingProvider), 100);
      await store.write('playback.repeat', 'all');
      await store.write('playback.volume', 'loud');
      expect(c.read(repeatSettingProvider), RepeatMode.all);
      expect(c.read(volumeSettingProvider), 100);
    },
  );

  group('fade and own-volume settings', () {
    test('keys and defaults: Off, own level off', () {
      expect(fadeInMsSetting.key, 'playback.fade_in_ms');
      expect(fadeOutMsSetting.key, 'playback.fade_out_ms');
      expect(ownVolumeSetting.key, 'playback.own_volume');
      expect(fadeInMsSetting.defaultValue, 0);
      expect(fadeOutMsSetting.defaultValue, 0);
      expect(ownVolumeSetting.defaultValue, isFalse);
    });

    test('the presets are Off, 100, 200, 300, 500 ms and 1 second', () {
      expect(fadeLengthPresets, [0, 100, 200, 300, 500, 1000]);
      for (final ms in fadeLengthPresets) {
        expect(roundTrip(fadeInMsSetting, ms), ms);
        expect(roundTrip(fadeOutMsSetting, ms), ms);
      }
      expect(roundTrip(ownVolumeSetting, true), isTrue);
    });

    test('an unknown length snaps to the nearest preset on decode', () {
      expect(fadeInMsSetting.decode(140), 100);
      expect(fadeInMsSetting.decode(160), 200);
      expect(fadeInMsSetting.decode(450), 500);
      expect(fadeOutMsSetting.decode(9999), 1000);
      expect(fadeOutMsSetting.decode(-5), 0);
      // A tie goes to the shorter fade.
      expect(snapFadeLength(400), 300);
      expect(fadeInMsSetting.decode(1000.0), 1000);
    });

    test('bad json throws, so the default is used', () {
      expect(() => fadeInMsSetting.decode('fast'), throwsFormatException);
      expect(() => fadeOutMsSetting.decode(null), throwsFormatException);
      expect(() => ownVolumeSetting.decode(1), throwsFormatException);
      final store = MemorySettingsStore();
      store.write('playback.fade_in_ms', 'fast');
      expect(readSetting(store, fadeInMsSetting), 0);
    });
  });

  group('replay gain settings', () {
    test('keys and defaults', () {
      expect(replayGainModeSetting.key, 'playback.replay_gain_mode');
      expect(replayGainPreampSetting.key, 'playback.replay_gain_preamp_db');
      expect(
        replayGainPreventClippingSetting.key,
        'playback.replay_gain_prevent_clipping',
      );
      expect(replayGainModeSetting.defaultValue, ReplayGainMode.off);
      expect(replayGainPreampSetting.defaultValue, 0);
      expect(replayGainPreventClippingSetting.defaultValue, isTrue);
    });

    test('round trips', () {
      for (final m in ReplayGainMode.values) {
        expect(roundTrip(replayGainModeSetting, m), m);
      }
      for (final p in replayGainPreampPresets) {
        expect(roundTrip(replayGainPreampSetting, p), p);
      }
      expect(roundTrip(replayGainPreventClippingSetting, false), isFalse);
    });

    test('preamp snaps on decode, bad json throws', () {
      expect(replayGainPreampSetting.decode(2), 3);
      expect(replayGainPreampSetting.decode(-2.6), -3);
      expect(replayGainPreampSetting.decode(99), 6);
      expect(replayGainPreampSetting.decode(double.nan), 0);
      expect(replayGainPreampSetting.decode(double.infinity), 0);
      expect(replayGainPreampSetting.encode(double.nan), 0);
      expect(replayGainPreampSetting.encode(double.infinity), 0);
      expect(() => replayGainPreampSetting.decode('x'), throwsFormatException);
      expect(() => replayGainModeSetting.decode('loud'), throwsFormatException);
      expect(
        () => replayGainPreventClippingSetting.decode(1),
        throwsFormatException,
      );
    });
  });

  group('silence settings', () {
    test('keys and defaults', () {
      expect(pauseAtSilenceSetting.key, 'playback.pause_at_silence');
      expect(pauseAtSilenceSetting.defaultValue, true);
      expect(
        resumeAfterSilenceMinSetting.key,
        'playback.resume_after_silence_min',
      );
      expect(resumeAfterSilenceMinSetting.defaultValue, 5);
      final store = MemorySettingsStore();
      expect(readSetting(store, pauseAtSilenceSetting), true);
      expect(readSetting(store, resumeAfterSilenceMinSetting), 5);
    });

    test('stops round-trip and snap', () {
      expect(silenceResumeStops, [0, 1, 2, 5, 10, 15, 30, 60, -1]);
      for (final m in silenceResumeStops) {
        expect(roundTrip(resumeAfterSilenceMinSetting, m), m);
      }
      expect(resumeAfterSilenceMinSetting.decode(7), 5);
      expect(resumeAfterSilenceMinSetting.decode(8), 10);
      expect(resumeAfterSilenceMinSetting.decode(3), 2);
      expect(resumeAfterSilenceMinSetting.decode(500), 60);
      expect(resumeAfterSilenceMinSetting.decode(-7), -1);
      expect(resumeAfterSilenceMinSetting.decode(10.0), 10);
    });

    test('limit as a duration', () {
      expect(silenceResumeLimit(0), Duration.zero);
      expect(silenceResumeLimit(15), const Duration(minutes: 15));
      expect(silenceResumeLimit(-1), isNull);
    });

    test('garbage is refused, reads as default', () {
      expect(() => pauseAtSilenceSetting.decode('on'), throwsFormatException);
      expect(
        () => resumeAfterSilenceMinSetting.decode('5'),
        throwsFormatException,
      );
      final store = MemorySettingsStore();
      store.write('playback.pause_at_silence', 1);
      store.write('playback.resume_after_silence_min', 'x');
      expect(readSetting(store, pauseAtSilenceSetting), true);
      expect(readSetting(store, resumeAfterSilenceMinSetting), 5);
    });

    test('providers read the defaults', () {
      final c = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        ],
      );
      addTearDown(c.dispose);
      expect(c.read(pauseAtSilenceProvider), true);
      expect(c.read(resumeAfterSilenceMinProvider), 5);
    });
  });
}
