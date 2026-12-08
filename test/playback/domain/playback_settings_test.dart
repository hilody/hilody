import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/platform/domain/setting.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/playback/domain/playback_settings.dart';
import 'package:kanaru/src/playback/domain/repeat_mode.dart';
import 'package:kanaru/src/playback/domain/replay_gain.dart';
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
}
