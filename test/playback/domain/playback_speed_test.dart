import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/playback_settings.dart';
import 'package:kanaru/src/playback/domain/playback_speed.dart';

void main() {
  group('snap', () {
    test('keeps the grid values as they are', () {
      for (var steps = 10; steps <= 40; steps++) {
        expect(PlaybackSpeed.snap(steps / 20), steps / 20);
      }
    });

    test('moves to the nearest 0.05 and clamps to 0.5..2', () {
      expect(PlaybackSpeed.snap(1.27), 1.25);
      expect(PlaybackSpeed.snap(1.28), 1.3);
      expect(PlaybackSpeed.snap(0.2), 0.5);
      expect(PlaybackSpeed.snap(9), 2);
      expect(PlaybackSpeed.snap(-3), 0.5);
    });

    test('not finite is 1', () {
      expect(PlaybackSpeed.snap(double.nan), 1);
      expect(PlaybackSpeed.snap(double.infinity), 1);
      expect(PlaybackSpeed.snap(double.negativeInfinity), 1);
    });
  });

  group('steps', () {
    test('1.1 is 22 steps and comes back as exactly 1.1', () {
      expect(PlaybackSpeed.stepsOf(1.1), 22);
      expect(PlaybackSpeed.fromSteps(22), 1.1);
    });

    test('clamps even the largest finite values before scaling', () {
      expect(PlaybackSpeed.stepsOf(double.maxFinite), PlaybackSpeed.maxSteps);
      expect(PlaybackSpeed.stepsOf(-double.maxFinite), PlaybackSpeed.minSteps);
    });

    test('stepped is whole steps, kept in range', () {
      expect(PlaybackSpeed.stepped(1, 1), 1.05);
      expect(PlaybackSpeed.stepped(1.95, 5), 2);
      expect(PlaybackSpeed.stepped(0.55, -5), 0.5);
      expect(PlaybackSpeed.stepped(1.1, 1), 1.15);
    });

    test('twenty one-step moves from 1 land on 2 with no drift', () {
      var v = 1.0;
      for (var i = 0; i < 20; i++) {
        v = PlaybackSpeed.stepped(v, 1);
      }
      expect(v, 2);
    });
  });

  group('format', () {
    test('always two decimals', () {
      expect(PlaybackSpeed.format(1), '1.00×');
      expect(PlaybackSpeed.format(2), '2.00×');
      expect(PlaybackSpeed.format(0.5), '0.50×');
      expect(PlaybackSpeed.format(1.25), '1.25×');
      expect(PlaybackSpeed.format(1.1), '1.10×');
      expect(PlaybackSpeed.format(1.05), '1.05×');
      expect(PlaybackSpeed.format(1.5), '1.50×');
    });

    test('the separator is a parameter (comma in Vietnamese)', () {
      expect(PlaybackSpeed.format(1.25, decimalSeparator: ','), '1,25×');
      expect(PlaybackSpeed.format(0.75, decimalSeparator: ','), '0,75×');
      expect(PlaybackSpeed.format(1, decimalSeparator: ','), '1,00×');
    });

    test('formatNumber is the same text without the times sign', () {
      expect(PlaybackSpeed.formatNumber(1.25), '1.25');
      expect(PlaybackSpeed.formatNumber(2, decimalSeparator: ','), '2,00');
      expect(PlaybackSpeed.formatNumber(0.5, decimalSeparator: ','), '0,50');
    });
  });

  test('every chip is on the grid and in range', () {
    for (final c in PlaybackSpeed.chips) {
      expect(PlaybackSpeed.snap(c), c);
    }
    expect(PlaybackSpeed.chips, [0.75, 1, 1.25, 1.5, 2]);
  });

  group('speedSetting', () {
    test('default 1, key playback.speed', () {
      expect(speedSetting.key, 'playback.speed');
      expect(speedSetting.defaultValue, 1);
    });

    test('decode snaps; not finite is 1; not a number throws', () {
      expect(speedSetting.decode(1.27), 1.25);
      expect(speedSetting.decode(3), 2);
      expect(speedSetting.decode(0), 0.5);
      expect(speedSetting.decode(double.nan), 1);
      expect(() => speedSetting.decode('fast'), throwsFormatException);
      expect(() => speedSetting.decode(null), throwsFormatException);
    });

    test('encode snaps too', () {
      expect(speedSetting.encode(1.1), 1.1);
      expect(speedSetting.encode(double.nan), 1);
    });
  });
}
