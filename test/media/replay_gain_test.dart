import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/replay_gain.dart';

void main() {
  test('normalizeReplayGainDb validates range, rounds to 2 decimals, and normalizes -0', () {
    expect(normalizeReplayGainDb(-7.214), -7.21);
    expect(normalizeReplayGainDb(-7.215), -7.22);
    expect(normalizeReplayGainDb(64), 64.0);
    expect(normalizeReplayGainDb(-64.0), -64.0);
    final zero = normalizeReplayGainDb(-0.004);
    expect(zero, 0.0);
    expect(zero!.isNegative, isFalse);

    expect(normalizeReplayGainDb(null), isNull);
    expect(normalizeReplayGainDb(64.01), isNull);
    expect(normalizeReplayGainDb(-64.01), isNull);
    expect(normalizeReplayGainDb(double.nan), isNull);
    expect(normalizeReplayGainDb(double.infinity), isNull);
    expect(normalizeReplayGainDb(double.negativeInfinity), isNull);
  });

  test(
    'normalizeReplayGainPeak accepts strictly positive finite peaks up to 10',
    () {
      expect(normalizeReplayGainPeak(0.988542), 0.988542);
      expect(normalizeReplayGainPeak(1), 1.0);
      expect(normalizeReplayGainPeak(10.0), 10.0);

      expect(normalizeReplayGainPeak(null), isNull);
      expect(normalizeReplayGainPeak(0), isNull);
      expect(normalizeReplayGainPeak(-0.1), isNull);
      expect(normalizeReplayGainPeak(10.01), isNull);
      expect(normalizeReplayGainPeak(double.nan), isNull);
      expect(normalizeReplayGainPeak(double.infinity), isNull);
    },
  );
}
