import 'bench_compare.dart' show Limit, limitFor, median;
import 'paired_judgement.dart';

export 'paired_judgement.dart';
import 'query_capture.dart' show StatementResult;

/// Paired replay: the judgement of the paired samples of one statement. Plain
/// Dart, no database, so it is tested on CI.

/// The result of one statement, after the rerun when it was UNSURE.
class StatementReport {
  StatementReport(
    this.id,
    this.measure,
    this.warm,
    this.cold,
    this.dart,
    this.verdict, {
    required this.rerun,
    this.dartMs,
    this.statements,
  });

  final String id;
  final Measure measure;
  final Judgement? warm;
  final Judgement? cold;

  /// Set for the writes in [dartJudged]; then it decides, and [warm] only
  /// shows the SQL ratio.
  final Judgement? dart;
  final Verdict verdict;
  final bool rerun;
  final double? dartMs;

  /// Statements of a write step (the probe of an append included).
  final int? statements;
  final failures = <String>[];

  bool get isControl => id.contains('control.');
  bool get failed => verdict == Verdict.over || failures.isNotEmpty;

  /// Median paired warm ratio (controls and the summary).
  double get warmRatio => median([
    for (var i = 0; i < measure.warm.pairs; i++)
      if (measure.warm.before[i] > 0)
        measure.warm.after[i] / measure.warm.before[i],
  ]);

  double? get coldRatio {
    final c = measure.cold;
    if (c == null) return null;
    return median([
      for (var i = 0; i < c.pairs; i++)
        if (c.before[i] > 0) c.after[i] / c.before[i],
    ]);
  }

  /// One short line.
  String line() {
    final w = measure.warm;
    final b = StringBuffer(
      'PAIR $id ${median(w.before).toStringAsFixed(3)} '
      '${median(w.after).toStringAsFixed(3)} '
      '${warm?.text() ?? 'ratio=${warmRatio.toStringAsFixed(3)}'}',
    );
    if (dart != null) {
      b.write(
        ' sql_ratio=${warmRatio.toStringAsFixed(3)} '
        'dart_ms=${dartMs!.toStringAsFixed(3)} ${dart!.text()}',
      );
    }
    if (cold != null) b.write(' COLD ${cold!.text()}');
    if (statements != null) b.write(' stmts=$statements');
    b.write(' pairs=${w.pairs}${rerun ? ' rerun' : ''}');
    b.write(
      ' ${failures.isNotEmpty && verdict != Verdict.over ? 'FAIL' : verdict.name.toUpperCase()}',
    );
    for (final f in failures) {
      b.write(' ($f)');
    }
    return b.toString();
  }
}

/// Judges [m] of statement [id]. [dartMs] is the Dart-inclusive time of the
/// write step in the before dump, when it has one.
StatementReport judge(
  String id,
  Measure m, {
  double? dartMs,
  bool decide = false,
  bool rerun = false,
  Limit? limitOverride,
  bool noLimit = false,
  int? statements,
}) {
  final limit = noLimit ? null : (limitOverride ?? limitFor(id));
  if (limit == null) {
    return StatementReport(
      id,
      m,
      null,
      null,
      null,
      Verdict.info,
      rerun: rerun,
      statements: statements,
    );
  }
  final warm = Judgement.ratio(m.warm, limit);
  final cold = m.cold == null ? null : Judgement.ratio(m.cold!, limit);
  Judgement? dart;
  final failures = <String>[];
  if (dartJudged.contains(id)) {
    if (dartMs == null || dartMs <= 0) {
      failures.add('dump has no Dart-inclusive time');
    } else {
      dart = Judgement.dartShare(m.warm, limit, dartMs);
    }
  }
  // A write that is judged on the whole write ignores its SQL ratio.
  final decisive = dartJudged.contains(id) ? [?dart] : [warm, ?cold];
  final verdicts = [for (final j in decisive) j.verdict(decide: decide)];
  final verdict = verdicts.contains(Verdict.over)
      ? Verdict.over
      : verdicts.contains(Verdict.unsure)
      ? Verdict.unsure
      : Verdict.ok;
  return StatementReport(
    id,
    m,
    warm,
    cold,
    dart,
    verdict,
    rerun: rerun,
    dartMs: dartMs,
    statements: statements,
  )..failures.addAll(failures);
}

/// Measures [id] with [pairs]; when the verdict is UNSURE, measures again once
/// with three times as many pairs and decides by the median of that run.
Future<StatementReport> decide(
  String id,
  Future<Measure> Function(int pairs) measure, {
  required int pairs,
  double? dartMs,
  bool noLimit = false,
  int? statements,
}) async {
  var m = await measure(pairs);
  var r = judge(
    id,
    m,
    dartMs: dartMs,
    noLimit: noLimit,
    statements: statements,
  );
  if (r.verdict != Verdict.unsure) return r;
  m = await measure(pairs * 3);
  return judge(
    id,
    m,
    dartMs: dartMs,
    decide: true,
    rerun: true,
    noLimit: noLimit,
    statements: statements,
  );
}

/// Ids that exist on one side only.
List<String> idMismatches(Set<String> before, Set<String> after) => [
  for (final id in before.difference(after)) '$id: only in the before dump',
  for (final id in after.difference(before)) '$id: only in the after dump',
];

/// A failure text when two executions of one statement returned different
/// rows; null when they agree.
String? resultMismatch(StatementResult before, StatementResult after) =>
    before.rows == after.rows && before.digest == after.digest
    ? null
    : 'rows differ: ${before.rows}/${before.digest} vs '
          '${after.rows}/${after.digest}';

/// Every failure of a replay: a statement over its limit or with a failure of
/// its own, then the dump-level ones ([extra]: ids on one side only, dumps of
/// different libraries). The test passes when this is empty.
List<String> failuresOf(List<StatementReport> reports, List<String> extra) => [
  for (final r in reports) ...[
    for (final f in r.failures) '${r.id}: $f',
    if (r.verdict == Verdict.over) '${r.id}: over its limit',
  ],
  ...extra,
];

/// The summary lines: counts, the worst ten warm ratios, failures, the
/// median ratio of the control statements (they read no `tracks` column, so
/// a value away from 1 is the machine's drift reaching one side only), SQLite version and wall time.
List<String> summary(
  List<StatementReport> reports, {
  required String sqlite,
  required Duration wall,
  List<String> extraFailures = const [],
  bool sameShape = true,
}) {
  final limited = [
    for (final r in reports)
      if (r.verdict != Verdict.info) r,
  ]..sort((a, b) => b.warmRatio.compareTo(a.warmRatio));
  final controls = [
    for (final r in reports)
      // Two shapes: only the controls that read tables whose size does not
      // depend on the local row count say anything about the machine.
      if (r.isControl && (sameShape || r.id.startsWith('control.play'))) r,
  ];
  String med(Iterable<double> v) =>
      v.isEmpty ? '-' : median(v.toList()).toStringAsFixed(3);
  final all = failuresOf(reports, extraFailures);
  return [
    'PAIR summary statements=${reports.length} '
        'failed=${reports.where((r) => r.failed).length} '
        'failures=${all.length}'
        ' sqlite=$sqlite wall_s=${wall.inSeconds}',
    for (final r in limited.take(10))
      'PAIR worst ${r.id} ratio=${r.warmRatio.toStringAsFixed(3)} '
          '${r.verdict.name.toUpperCase()}',
    for (final f in all) 'PAIR failure $f',
    'PAIR control warm_ratio=${med(controls.map((r) => r.warmRatio))} '
        'cold_ratio=${med([for (final r in controls) ?r.coldRatio])} '
        'n=${controls.length}',
  ];
}
