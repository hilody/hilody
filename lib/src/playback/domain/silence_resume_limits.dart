/// Minutes a pause at silence may wait for the sound to come back. 0 is
/// "never", -1 is "always".
const List<int> silenceResumeStops = [0, 1, 2, 5, 10, 15, 30, 60, -1];

/// The stop used when nothing is stored.
const int silenceResumeDefaultMin = 5;

/// [min] moved to the nearest stop (the smaller one on a tie). Any negative
/// value is -1 (always); a value past the last minute stop is 60.
int snapSilenceResumeMin(int min) {
  if (min < 0) return -1;
  return silenceResumeStops
      .where((s) => s >= 0)
      .reduce((best, s) => (s - min).abs() < (best - min).abs() ? s : best);
}

/// How long a pause may wait for [min] (already a stop); null = no limit.
Duration? silenceResumeLimit(int min) =>
    min < 0 ? null : Duration(minutes: min);
