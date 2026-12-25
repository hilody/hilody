import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';

import '../../support/memory_settings_store.dart';

/// The filter gains written in an `af` value.
List<double> _sentGains(String af) {
  final gains = List.filled(10, 0.0);
  for (final m in RegExp(r'@b(\d)=[^,\]]*:g=([-\d.]+)').allMatches(af)) {
    gains[int.parse(m[1]!)] = double.parse(m[2]!);
  }
  return gains;
}

List<double> _one(int band, double db) => [
  for (var i = 0; i < 10; i++) i == band ? db : 0,
];

void main() {
  test('off and flat by default, automatic level on', () {
    final s = EqualizerState();
    expect(s.enabled, isFalse);
    expect(s.gains, List.filled(10, 0.0));
    expect(s.preset, 'flat');
    expect(s.autoVolume, isTrue);
    expect(equalizerSetting.defaultValue, s);
  });

  test('levels are rounded to 0.1, clamped, finite and always ten', () {
    final s = EqualizerState(gains: [3.34, -20, 20, double.nan, -0.04]);
    expect(s.gains, [3.3, -12, 12, 0, 0, 0, 0, 0, 0, 0]);
    expect(s.gains[4].isNegative, isFalse);
    expect(equalizerStepDb, 0.5);
  });

  test('0.1 dB levels survive storage and reach the filter', () async {
    final store = MemorySettingsStore();
    final gains = <double>[3.3, -1.1, 0, 0, 0, 0, 0, 0, 0, 0];
    await writeSetting(
      store,
      equalizerSetting,
      EqualizerState(enabled: true, gains: gains, preset: null),
    );
    final back = readSetting(store, equalizerSetting);
    expect(back.gains, gains);
    final sent = _sentGains(back.mpvFilter);
    for (var i = 0; i < 2; i++) {
      expect(
        equalizerResponseDb(sent, equalizerFrequencies[i]),
        closeTo(gains[i], 0.1),
      );
    }
  });

  test('value equality covers every field', () {
    final a = EqualizerState(enabled: true, gains: _one(1, 3));
    expect(a, EqualizerState(enabled: true, gains: _one(1, 3)));
    expect(
      a.hashCode,
      EqualizerState(enabled: true, gains: _one(1, 3)).hashCode,
    );
    for (final other in [
      EqualizerState(gains: _one(1, 3)),
      EqualizerState(enabled: true, gains: _one(1, 4)),
      EqualizerState(enabled: true, gains: _one(1, 3), preset: null),
      EqualizerState(enabled: true, gains: _one(1, 3), autoVolume: false),
    ]) {
      expect(a, isNot(other));
    }
  });

  test('built-in presets carry the designed levels', () {
    expect(EqualizerPreset.values.map((p) => p.name), [
      'flat', 'bass', 'treble', 'vocal', 'pop', //
      'rock', 'edm', 'jazz', 'classic', 'night',
    ]);
    expect([for (final p in EqualizerPreset.values) p.gains], const [
      [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      [6, 5, 4, 2, 0, 0, 0, 0, 0, 0],
      [0, 0, 0, 0, 0, 1, 2, 4, 5, 6],
      [-3, -2, -1, 1, 3, 4, 3, 2, 0, -1],
      [-1, 1, 3, 4, 2, 0, -1, -1, 1, 2],
      [5, 4, 2, 0, -1.5, -1, 1, 3, 4, 4.5],
      [5, 4.5, 2, 0, -2, 1, 0, 2, 4, 5],
      [3, 2, 1, 2, -1.5, -1.5, 0, 1, 2.5, 3],
      [3, 2.5, 2, 1, 0, 0, 0, 1.5, 2.5, 3],
      [-6, -5, -3, 0, 1, 2, 2, 1, -2, -4],
    ]);
  });

  group('mpv filter', () {
    test('one graph on doubles, the solved gains', () {
      final s = EqualizerState(
        enabled: true,
        autoVolume: false,
        gains: EqualizerPreset.rock.gains,
      );
      expect(
        s.mpvFilter,
        'format=doublep,@eq:lavfi=['
        'equalizer@b0=f=31.25:t=q:w=1.4142:g=4.42,'
        'equalizer@b1=f=62.5:t=q:w=1.4142:g=2.95,'
        'equalizer@b2=f=125:t=q:w=1.4142:g=1.38,'
        'equalizer@b3=f=250:t=q:w=1.4142:g=-0.11,'
        'equalizer@b4=f=500:t=q:w=1.4142:g=-1.43,'
        'equalizer@b5=f=1000:t=q:w=1.4142:g=-0.99,'
        'equalizer@b6=f=2000:t=q:w=1.4142:g=0.70,'
        'equalizer@b7=f=4000:t=q:w=1.4142:g=2.36,'
        'equalizer@b8=f=8000:t=q:w=1.4142:g=3.35,'
        'equalizer@b9=f=16000:t=q:w=1.4142:g=4.24]',
      );
    });

    test('the level is lowered by the peak inside the same graph', () {
      final s = EqualizerState(enabled: true, gains: _one(5, 12));
      expect(
        s.mpvFilter,
        'format=doublep,@eq:lavfi=['
        'equalizer@pre=f=1000:t=q:w=0.0001:g=-12.00,'
        'equalizer@b3=f=250:t=q:w=1.4142:g=-0.09,'
        'equalizer@b4=f=500:t=q:w=1.4142:g=-2.66,'
        'equalizer@b5=f=1000:t=q:w=1.4142:g=12.97,'
        'equalizer@b6=f=2000:t=q:w=1.4142:g=-2.64,'
        'equalizer@b7=f=4000:t=q:w=1.4142:g=-0.09]',
      );
    });

    test('filters under 0.05 dB are left out', () {
      final s = EqualizerState(enabled: true, gains: _one(5, 0.1));
      expect('equalizer@b'.allMatches(s.mpvFilter), hasLength(1));
    });

    test('all ten bands stay in one lavfi', () {
      final s = EqualizerState(enabled: true, gains: List.filled(10, 3));
      expect('lavfi='.allMatches(s.mpvFilter), hasLength(1));
      expect(s.mpvFilter, startsWith('format=doublep,'));
      expect('equalizer@b'.allMatches(s.mpvFilter), hasLength(10));
    });

    test('cuts only need no level change', () {
      final s = EqualizerState(enabled: true, gains: List.filled(10, -6));
      expect(s.reductionDb, 0);
      expect(s.mpvFilter, isNot(contains('@pre')));
    });

    test('empty when off or flat', () {
      expect(EqualizerState(gains: _one(5, 6)).mpvFilter, '');
      expect(EqualizerState(enabled: true).mpvFilter, '');
    });
  });

  group('response', () {
    final cases = {
      'rock': EqualizerPreset.rock.gains,
      'all +12': List.filled(10, 12.0),
      'one +12': _one(5, 12),
      'alternating': [for (var i = 0; i < 10; i++) i.isEven ? 12.0 : -12.0],
    };
    for (final MapEntry(key: name, value: levels) in cases.entries) {
      test('$name: the curve passes through the levels', () {
        final gains = equalizerFilterGains(levels);
        for (var i = 0; i < 10; i++) {
          expect(
            equalizerResponseDb(gains, equalizerFrequencies[i]),
            closeTo(levels[i], 0.1),
            reason: 'band $i',
          );
        }
      });
    }

    test('flat levels solve to exactly no gain', () {
      expect(equalizerFilterGains(List.filled(10, 0)), List.filled(10, 0.0));
    });

    test('peaks', () {
      double peak(List<double> levels) =>
          equalizerPeakDb(equalizerFilterGains(levels));
      expect(peak(_one(5, 12)), closeTo(12, 0.1));
      expect(peak(List.filled(10, 12)), closeTo(12.1, 0.1));
      expect(peak(EqualizerPreset.rock.gains), closeTo(5, 0.1));
      final rock = equalizerFilterGains(EqualizerPreset.rock.gains);
      expect(rock.reduce(math.min), closeTo(-1.4, 0.1));
      expect(rock.reduce(math.max), closeTo(4.4, 0.1));
    });

    test('the grid is within 0.1 dB of a much finer one', () {
      for (final preset in EqualizerPreset.values) {
        final gains = equalizerFilterGains(preset.gains);
        var fine = 0.0;
        for (var hz = 20.0; hz <= 20000; hz *= 1.001) {
          fine = math.max(fine, equalizerResponseDb(gains, hz));
        }
        expect(equalizerPeakDb(gains), closeTo(fine, 0.1));
      }
    });
  });

  test('preset names: trimmed, 1-40 characters, unique ignoring case', () {
    final others = [
      EqualizerUserPreset(id: 'a', name: '  Sony  ', gains: const []),
    ];
    expect(others.single.name, 'Sony');
    expect(equalizerNameProblem('   ', others), EqualizerNameProblem.empty);
    expect(
      equalizerNameProblem('x' * 41, others),
      EqualizerNameProblem.tooLong,
    );
    expect(equalizerNameProblem(' ${'x' * 40} ', others), isNull);
    expect(equalizerNameProblem(' sONY ', others), EqualizerNameProblem.taken);
  });

  group('settings', () {
    Future<T> read<T>(Setting<T> setting, Object? raw) async {
      final store = MemorySettingsStore();
      await store.write(setting.key, raw);
      return readSetting(store, setting);
    }

    test('keys, and a round trip', () async {
      expect(equalizerSetting.key, 'playback.equalizer');
      expect(equalizerPresetsSetting.key, 'playback.equalizer_presets');
      final state = EqualizerState(
        enabled: true,
        gains: _one(2, -4.5),
        preset: null,
        autoVolume: false,
      );
      expect(
        await read(equalizerSetting, equalizerSetting.encode(state)),
        state,
      );
      final presets = [
        EqualizerUserPreset(id: 'a', name: 'Sony', gains: _one(0, 4)),
      ];
      expect(
        await read(
          equalizerPresetsSetting,
          equalizerPresetsSetting.encode(presets),
        ),
        presets,
      );
    });

    test('bad values are clamped or fall back, never thrown', () async {
      expect(await read(equalizerSetting, 'nope'), EqualizerState());
      expect(
        await read(equalizerSetting, {
          'enabled': 'yes',
          'gains': [99, 'x', double.nan, double.infinity, -99],
          'preset': 3,
          'auto_volume': null,
        }),
        EqualizerState(gains: [12, 0, 0, 0, -12], preset: null),
      );
      expect(
        await read(equalizerSetting, {'enabled': true, 'gains': 5}),
        EqualizerState(enabled: true, preset: null),
      );
      expect(await read(equalizerPresetsSetting, {'a': 1}), isEmpty);
    });

    test('a broken preset does not lose the others', () async {
      final presets = await read(equalizerPresetsSetting, [
        7,
        {'id': 'a', 'name': 'A', 'gains': <int>[]},
        {'name': 'no id', 'gains': <int>[]},
        {'id': 'b', 'name': '  ', 'gains': <int>[]},
        {'id': 'c', 'name': 'C', 'gains': 'x'},
        {'id': 'a', 'name': 'same id', 'gains': <int>[]},
        {'id': 'd', 'name': 'a', 'gains': <int>[]},
        {'id': 'e', 'name': 'E', 'gains': <int>[]},
      ]);
      expect(presets.map((p) => p.id), ['a', 'e']);
    });
  });
}
