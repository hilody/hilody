import 'bench_compare.dart' show Limit, median;

/// Before and after times of one statement, `before[i]` and `after[i]` taken
/// next to each other (milliseconds per execution).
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

enum Verdict { ok, unsure, over, info }

/// How far [limit] is from the middle of the paired statistic, within this
/// many points of the baseline, a verdict is UNSURE (when the quartiles
/// straddle the limit too).
const double unsureMargin = 0.03;

/// The median and quartiles of one paired statistic against its limit. The
/// statistic is the paired ratio (`after / before`, limit `1 + r`), or for a
/// baseline under [Limit.floorBelowMs] the paired difference in ms (limit
/// +0.2 ms), or for a write judged against its whole Dart time the paired
/// difference over that time (limit `r`).
class Judgement {
  Judgement._(
    this.kind,
    this.stats,
    this.limit,
    this.margin,
    this.medBefore,
    this.medAfter,
  );

  final String kind; // ratio | abs | dart
  final List<double> stats;
  final double limit;
  final double margin;
  final double medBefore;
  final double medAfter;

  double get mid => _at(0.5);
  double get q1 => _at(0.25);
  double get q3 => _at(0.75);

  double _at(double p) {
    final s = [...stats]..sort();
    return s[(s.length * p).floor().clamp(0, s.length - 1)];
  }

  bool get over => mid > limit + 1e-9;

  /// The limit lies inside the middle half of the pairs and the median is
  /// close to it: one more look decides.
  bool get unsure =>
      q1 <= limit && limit <= q3 && (mid - limit).abs() <= margin;

  Verdict verdict({bool decide = false}) => unsure && !decide
      ? Verdict.unsure
      : over
      ? Verdict.over
      : Verdict.ok;

  /// `ratio=1.043 q1=0.98 q3=1.07`; the statistic of an `abs` or `dart`
  /// judgement is a difference.
  String text() =>
      '${kind == 'ratio'
          ? 'ratio'
          : kind == 'abs'
          ? 'diff_ms'
          : 'dart_share'}'
      '=${mid.toStringAsFixed(3)} q1=${q1.toStringAsFixed(3)} '
      'q3=${q3.toStringAsFixed(3)}';

  /// Judges [s] against [limit]; under 2 ms (median of the baseline) the
  /// absolute allowance applies, as in `Limit.allows`.
  static Judgement ratio(PairedSamples s, Limit limit) {
    final mb = median(s.before), ma = median(s.after);
    if (mb < Limit.floorBelowMs) {
      return Judgement._(
        'abs',
        [for (var i = 0; i < s.pairs; i++) s.after[i] - s.before[i]],
        Limit.floorAllowMs,
        unsureMargin * mb,
        mb,
        ma,
      );
    }
    return Judgement._(
      'ratio',
      [
        for (var i = 0; i < s.pairs; i++)
          s.before[i] > 0 ? s.after[i] / s.before[i] : 1.0,
      ],
      1 + limit.ratio,
      unsureMargin,
      mb,
      ma,
    );
  }

  /// A write judged by its growth as a share of the whole write, Dart code
  /// included ([dartMs]), not of its SQL time alone.
  static Judgement dartShare(PairedSamples s, Limit limit, double dartMs) =>
      Judgement._(
        'dart',
        [for (var i = 0; i < s.pairs; i++) (s.after[i] - s.before[i]) / dartMs],
        limit.ratio,
        unsureMargin,
        median(s.before),
        median(s.after),
      );
}

/// Write steps whose limit is for the whole write as the user feels it.
const dartJudged = {
  'write.savedQueueLocal',
  'write.savedQueueRemote',
  'write.playlistAddLocal',
};
