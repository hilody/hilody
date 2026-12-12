import 'bench_compare.dart' show limitFor, median;
import 'paired_judgement.dart';
import 'query_capture.dart' show StatementResult;

export 'paired_judgement.dart';

/// Paired replay: the verdict of the paired samples of one statement, and the
/// summary. Plain Dart, no database, so it is tested on CI.

/// The result of one statement, after the rerun when it was UNSURE.
class StatementReport {
  StatementReport(
    this.id,
    this.measure,
    this.warm,
    this.cold,
    this.growth,
    this.verdict, {
    required this.rerun,
    this.sqlShare,
    this.statements,
  });

  final String id;
  final Measure measure;
  final Judgement? warm;
  final Judgement? cold;

  /// Set for the writes in [shareJudged]; then it decides, and [warm] only
  /// shows the SQL ratio.
  final Judgement? growth;
  final Verdict verdict;
  final bool rerun;
  final double? sqlShare;

  /// Statements of a write step (the probe of an append included).
  final int? statements;
  final failures = <String>[];

  bool get isControl => id.contains('control.');
  bool get failed =>
      verdict == Verdict.over ||
      verdict == Verdict.unsure ||
      failures.isNotEmpty;

  /// Median paired warm ratio (controls and the summary).
  double get warmRatio => _ratio(measure.warm);

  double? get coldRatio => measure.cold == null ? null : _ratio(measure.cold!);

  static double _ratio(PairedSamples s) => median([
    for (var i = 0; i < s.pairs; i++)
      if (s.before[i] > 0) s.after[i] / s.before[i],
  ]);

  /// One short line.
  String line() {
    final w = measure.warm;
    final b = StringBuffer(
      'PAIR $id ${median(w.before).toStringAsFixed(3)} '
      '${median(w.after).toStringAsFixed(3)} '
      '${warm?.text() ?? 'ratio=${warmRatio.toStringAsFixed(3)}'}',
    );
    if (growth != null) {
      b.write(
        ' sql_ratio=${warmRatio.toStringAsFixed(3)} '
        'share=${sqlShare!.toStringAsFixed(3)} ${growth!.text()}',
      );
    }
    if (cold != null) b.write(' COLD ${cold!.text()}');
    if (statements != null) b.write(' stmts=$statements');
    b.write(' pairs=${w.pairs}${rerun ? ' rerun' : ''}');
    final label = failures.isNotEmpty && verdict != Verdict.over
        ? 'FAIL'
        : verdict.name.toUpperCase();
    b.write(' $label');
    for (final f in failures) {
      b.write(' ($f)');
    }
    return b.toString();
  }
}

/// Judges [m] of statement [id]. [sqlShare] is the share of SQL in the whole
/// write step, from the before dump, for the writes in [shareJudged].
StatementReport judge(
  String id,
  Measure m, {
  double? sqlShare,
  bool rerun = false,
  bool noLimit = false,
  int? statements,
}) {
  final limit = noLimit ? null : limitFor(id);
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
  Judgement? growth;
  final failures = <String>[];
  if (shareJudged.contains(id)) {
    if (sqlShare == null || sqlShare <= 0) {
      failures.add('dump has no SQL share of the whole write');
    } else {
      growth = Judgement.growth(m.warm, limit, sqlShare);
    }
  }
  // A write judged on the whole write ignores its SQL ratio.
  final decisive = shareJudged.contains(id) ? [?growth] : [warm, ?cold];
  final verdicts = [for (final j in decisive) j.verdict];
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
    growth,
    verdict,
    rerun: rerun,
    sqlShare: sqlShare,
    statements: statements,
  )..failures.addAll(failures);
}

/// Measures [id] with [pairs]; when the verdict is UNSURE, measures again once
/// with three times as many pairs. Still undecided: the verdict stays UNSURE
/// and the replay fails.
Future<StatementReport> decide(
  String id,
  Future<Measure> Function(int pairs) measure, {
  required int pairs,
  double? sqlShare,
  bool noLimit = false,
  int? statements,
}) async {
  final first = judge(
    id,
    await measure(pairs),
    sqlShare: sqlShare,
    noLimit: noLimit,
    statements: statements,
  );
  if (first.verdict != Verdict.unsure) return first;
  return judge(
    id,
    await measure(pairs * 3),
    sqlShare: sqlShare,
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

/// How far the control statements moved between the two sides.
typedef ControlDrift = ({double? warm, double? cold, int count});

/// The median ratio of the control statements (they read no `tracks` column,
/// so a value away from 1 is something other than the change favouring one
/// side). Two shapes: only the controls whose tables do not depend on the
/// local row count.
ControlDrift controlDrift(
  List<StatementReport> reports, {
  bool sameShape = true,
}) {
  final controls = [
    for (final r in reports)
      if (r.isControl && (sameShape || r.id.startsWith('control.play'))) r,
  ];
  final cold = [for (final r in controls) ?r.coldRatio];
  return (
    warm: controls.isEmpty
        ? null
        : median([for (final r in controls) r.warmRatio]),
    cold: cold.isEmpty ? null : median(cold),
    count: controls.length,
  );
}

/// Every failure of a replay: a statement over its limit, undecided or with a
/// failure of its own, controls that moved (outside 0.97-1.03: one side is
/// favoured, so nothing is decided), then the dump-level ones ([extra]).
/// The test passes when this is empty.
List<String> failuresOf(
  List<StatementReport> reports,
  List<String> extra, {
  bool sameShape = true,
}) {
  final drift = controlDrift(reports, sameShape: sameShape);
  final moved = [
    drift.warm,
    drift.cold,
  ].any((v) => v != null && (v < 0.97 || v > 1.03));
  return [
    for (final r in reports) ...[
      for (final f in r.failures) '${r.id}: $f',
      if (r.verdict == Verdict.over) '${r.id}: over its limit',
      if (r.verdict == Verdict.unsure)
        '${r.id}: not decided (rerun with BENCH_ONLY=${r.id} on a quiet '
            'machine)',
    ],
    if (moved)
      'not decided: the controls moved (warm ${drift.warm?.toStringAsFixed(3)}'
          ', cold ${drift.cold?.toStringAsFixed(3)}, outside 0.97-1.03); '
          'rerun on a quiet machine',
    ...extra,
  ];
}

/// The summary lines: counts, the worst ten warm ratios, the failures, the
/// control drift, the SQLite versions and the wall time.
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
  final all = failuresOf(reports, extraFailures, sameShape: sameShape);
  final drift = controlDrift(reports, sameShape: sameShape);
  String text(double? v) => v == null ? '-' : v.toStringAsFixed(3);
  return [
    'PAIR summary statements=${reports.length} '
        'failed=${reports.where((r) => r.failed).length} '
        'failures=${all.length} $sqlite wall_s=${wall.inSeconds}',
    for (final r in limited.take(10))
      'PAIR worst ${r.id} ratio=${r.warmRatio.toStringAsFixed(3)} '
          '${r.verdict.name.toUpperCase()}',
    for (final f in all) 'PAIR failure $f',
    'PAIR control warm_ratio=${text(drift.warm)} cold_ratio=${text(drift.cold)}'
        ' n=${drift.count}',
  ];
}
