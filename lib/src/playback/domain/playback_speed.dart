/// The playback speed: one global value from [min] to [max] on a grid of
/// [step], counted in whole steps so a held key never drifts (1.1 stays 1.1).
abstract final class PlaybackSpeed {
  static const double min = 0.5;
  static const double max = 2;
  static const double normal = 1;

  /// Grid size: speeds are whole multiples of 1 / [stepsPerUnit].
  static const int stepsPerUnit = 20;
  static const double step = 1 / stepsPerUnit;

  /// Quick picks of the sound sheet.
  static const List<double> chips = [0.75, 1, 1.25, 1.5, 2];

  static const int minSteps = 10; // 0.5 × 20
  static const int maxSteps = 40; // 2 × 20

  /// [value] moved to the nearest grid point inside [min]..[max]; a value
  /// that is not finite is [normal].
  static double snap(double value) =>
      value.isFinite ? fromSteps(stepsOf(value)) : normal;

  /// Whole steps of [value] (0.05 each), clamped to the range; not finite
  /// gives the steps of [normal].
  static int stepsOf(double value) => value.isFinite
      ? (value * stepsPerUnit).round().clamp(minSteps, maxSteps)
      : stepsPerUnit;

  /// The speed [steps] whole steps from zero. Divides, so 22 gives 1.1.
  static double fromSteps(int steps) =>
      steps.clamp(minSteps, maxSteps) / stepsPerUnit;

  /// [current] moved by [delta] whole steps, kept in range.
  static double stepped(double current, int delta) =>
      fromSteps(stepsOf(current) + delta);

  /// "1,25×" or "1.25×": always two decimals ("1,00×", "0,50×"), so the text
  /// keeps its width while a slider moves; [decimalSeparator] sits between the
  /// parts ("," for Vietnamese, "." for English).
  static String format(double speed, {String decimalSeparator = '.'}) =>
      '${formatNumber(speed, decimalSeparator: decimalSeparator)}×';

  /// [format] without the times sign: "1,25", "2,00".
  static String formatNumber(double speed, {String decimalSeparator = '.'}) {
    final steps = stepsOf(speed);
    final whole = steps ~/ stepsPerUnit;
    final hundredths = (steps % stepsPerUnit) * 5;
    return '$whole$decimalSeparator${hundredths.toString().padLeft(2, '0')}';
  }
}
