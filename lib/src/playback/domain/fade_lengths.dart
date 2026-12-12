/// Lengths the play and pause fades can take, ms. 0 is "Off".
const List<int> fadeLengthPresets = [0, 100, 200, 300, 500, 1000];

/// [ms] moved to the nearest preset (the smaller one on a tie); a negative
/// value is 0.
int snapFadeLength(int ms) {
  if (ms <= 0) return 0;
  return fadeLengthPresets.reduce(
    (best, p) => (p - ms).abs() < (best - ms).abs() ? p : best,
  );
}
