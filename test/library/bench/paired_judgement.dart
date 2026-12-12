import 'bench_compare.dart' show Limit, median;

/// Fewest pairs that can give a confidence interval of the median.
const int minPairs = 9;

/// The 1-based ranks `(lo, hi)` of the order statistics that bound the median
/// of [n] pairs with about 96 % confidence: the largest `k` whose chance of
/// at most `k - 1` of `n` fair coin flips is 2 % or less, then `k` and
/// `n + 1 - k` (9 pairs: 2nd and 8th, 15: 4th and 12th, 45: 16th and 30th).
(int, int) intervalRanks(int n) {
  if (n < minPairs) {
    throw ArgumentError.value(n, 'n', 'at least $minPairs pairs');
  }
  var pmf = 1.0;
  for (var i = 0; i < n; i++) {
    pmf /= 2;
  }
  var cumulative = pmf;
  var k = 1;
  // cumulative = chance of at most k - 1 flips: the next k needs one more.
  while (true) {
    pmf = pmf * (n - k + 1) / k;
    final next = cumulative + pmf;
    if (next > 0.02) break;
    cumulative = next;
    k++;
  }
  return (k, n + 1 - k);
}

/// Before and after times of one statement, `before[i]` and `after[i]` taken
/// next to each other (milliseconds per execution). Pair `i` runs the before
/// side first when `i` is even, the after side first when it is odd.
class PairedSamples {
  const PairedSamples(this.before, this.after);

  final List<double> before;
  final List<double> after;

  int get pairs => before.length;
}

/// Warm and cold samples of one statement or write step.
class Measure {
  const Measure(this.warm, {this.cold});

  final PairedSamples warm;
  final PairedSamples? cold;
}

/// `unsure` is a statement the pairs cannot decide, even after the rerun.
enum Verdict { ok, over, unsure, info }

/// One paired statistic against its limit. The statistic is the paired
/// ratio `after / before` (limit `1 + r`); for a baseline under
/// [Limit.floorBelowMs] the paired difference in ms (limit +0.2 ms); for a
/// write judged by the whole write, the paired growth `(ratio - 1) * share`
/// (limit `r`).
///
/// The verdict uses the interval of the median ([intervalRanks]): OK when its
/// upper end is within the limit, OVER when its lower end is above it, else
/// UNSURE (more pairs decide).
class Judgement {
  Judgement._(this.kind, this.stats, this.limit);

  final String kind; // ratio | abs | growth
  final List<double> stats;
  final double limit;

  static const _eps = 1e-9;

  /// The point value: the mean of the median of the pairs that ran before
  /// first and of those that ran after first (an order effect cancels).
  double get mid {
    final even = [for (var i = 0; i < stats.length; i += 2) stats[i]];
    final odd = [for (var i = 1; i < stats.length; i += 2) stats[i]];
    return odd.isEmpty ? median(even) : (median(even) + median(odd)) / 2;
  }

  double get lo => _sorted[intervalRanks(stats.length).$1 - 1];
  double get hi => _sorted[intervalRanks(stats.length).$2 - 1];

  List<double> get _sorted => [...stats]..sort();

  Verdict get verdict => hi <= limit + _eps
      ? Verdict.ok
      : lo > limit + _eps
      ? Verdict.over
      : Verdict.unsure;

  /// `ratio=1.043 ci=0.980..1.070`.
  String text() {
    final name = switch (kind) {
      'ratio' => 'ratio',
      'abs' => 'diff_ms',
      _ => 'growth',
    };
    return '$name=${mid.toStringAsFixed(3)} '
        'ci=${lo.toStringAsFixed(3)}..${hi.toStringAsFixed(3)}';
  }

  /// Judges [s] against [limit]; under 2 ms (median of the baseline) the
  /// absolute allowance applies, as in `Limit.allows`.
  static Judgement ratio(PairedSamples s, Limit limit) {
    final mb = median(s.before);
    if (mb < Limit.floorBelowMs) {
      return Judgement._('abs', [
        for (var i = 0; i < s.pairs; i++) s.after[i] - s.before[i],
      ], Limit.floorAllowMs);
    }
    return Judgement._('ratio', [
      for (var i = 0; i < s.pairs; i++)
        s.before[i] > 0 ? s.after[i] / s.before[i] : 1.0,
    ], 1 + limit.ratio);
  }

  /// A write judged by its growth as a share of the whole write: the paired
  /// SQL ratio minus one, times [share] (SQL time over whole-step time, a
  /// ratio measured in the dump).
  static Judgement growth(PairedSamples s, Limit limit, double share) =>
      Judgement._('growth', [
        for (var i = 0; i < s.pairs; i++)
          ((s.before[i] > 0 ? s.after[i] / s.before[i] : 1.0) - 1) * share,
      ], limit.ratio);
}

/// Write steps whose limit is for the whole write as the user feels it (Dart
/// work included), so they are judged by [Judgement.growth].
const shareJudged = {
  'write.savedQueueLocal',
  'write.savedQueueRemote',
  'write.playlistAddLocal',
  'write.scanInsert',
  'write.scanReread',
};
