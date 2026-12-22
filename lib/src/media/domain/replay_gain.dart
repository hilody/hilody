/// Maximum accepted absolute ReplayGain value in dB.
const maxReplayGainDb = 64.0;

/// Maximum accepted ReplayGain sample peak (must be strictly positive).
const maxReplayGainPeak = 10.0;

/// Validates a ReplayGain value in dB, rounds it to two decimal places, and
/// normalizes `-0.0` to `0.0`. Returns `null` for non-finite or out-of-range
/// values.
double? normalizeReplayGainDb(num? value) {
  if (value == null || !value.isFinite) return null;
  final d = value.toDouble();
  if (d.abs() > maxReplayGainDb) return null;
  final rounded = (d * 100).round() / 100;
  return rounded == 0 ? 0.0 : rounded;
}

/// Validates a ReplayGain sample peak in `(0, maxReplayGainPeak]`. Returns
/// `null` for non-finite or out-of-range values.
double? normalizeReplayGainPeak(num? value) {
  if (value == null || !value.isFinite) return null;
  final d = value.toDouble();
  if (d <= 0 || d > maxReplayGainPeak) return null;
  return d;
}
