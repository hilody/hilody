// The comparison of two sides of rounds. Plain Dart (dart:math only).
import 'dart:math' as math;

import 'bench_log.dart';

/// Allowed growth of a statement: a ratio, and the absolute allowance used
/// instead when the baseline is under [floorBelowMs].
class Limit {
  const Limit(this.ratio);
  final double ratio;
  static const double floorBelowMs = 2;
  static const double floorAllowMs = 0.2;

  bool allows(double before, double after) => before < floorBelowMs
      ? after - before <= floorAllowMs + 1e-9
      : after <= before * (1 + ratio);

  /// Whether the two best rounds disagree: the second lowest is more than
  /// the limit above the lowest (or more than 0.2 ms, under 2 ms), so one
  /// lucky round never decides. Not computable from fewer than two rounds.
  bool noisy(List<double> values) {
    if (values.length < 2) return false;
    final v = [...values]..sort();
    return v[0] < floorBelowMs
        ? v[1] - v[0] > floorAllowMs
        : v[1] > v[0] * (1 + ratio);
  }
}

/// The limit of statement [stmt]; null when it is only reported: a
/// user-playlist add of online songs (setting `in_library` is the feature)
/// and the control statements.
Limit? limitFor(String stmt) {
  if (stmt == 'write.playlistAddRemote' || stmt.contains('control.')) {
    return null;
  }
  if (stmt == 'write.scanInsert' || stmt == 'write.scanReread') {
    return const Limit(0.05);
  }
  if (stmt == 'write.sourceHide' ||
      stmt == 'write.sourceUnhide' ||
      stmt.startsWith('write.dupHiding')) {
    return const Limit(0.25);
  }
  return const Limit(0.10);
}

double median(List<double> v) {
  final s = [...v]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// The best round: interference on a shared machine only adds time, so the
/// lowest round's median is the closest to the cost of the query.
double best(List<double> v) => v.reduce(math.min);

/// Spread of all rounds as a share of their median, in percent (information).
double spreadPct(List<double> v) {
  if (v.length < 2) return 0;
  final m = median(v);
  return m == 0 ? 0 : (v.reduce(math.max) - v.reduce(math.min)) / m * 100;
}

/// Every round of one side, keyed by `stmt@shape` (or by `stmt` when a shape
/// filter picks the shape of the side).
class Side {
  Side(this.main, List<ParsedLog> extra, String? shape) {
    for (final log in [...main, ...extra]) {
      final round = <String, BenchLine>{};
      for (final l in log.lines) {
        if (shape != null && l.shape != shape) continue;
        round[_key(l.stmt, l.shape, shape)] = l;
      }
      final isMain = main.contains(log);
      (isMain ? rounds : extraRounds).add(round);
      for (final e in log.plans.entries) {
        final at = e.key.lastIndexOf('@');
        final stmtShape = e.key.substring(at + 1);
        if (shape != null && stmtShape != shape) continue;
        plans.putIfAbsent(
          _key(e.key.substring(0, at), stmtShape, shape),
          () => e.value,
        );
      }
    }
  }

  final List<ParsedLog> main;
  final rounds = <Map<String, BenchLine>>[];
  final extraRounds = <Map<String, BenchLine>>[];
  final plans = <String, String>{};

  static String _key(String stmt, String shape, String? filter) =>
      filter == null ? '$stmt@$shape' : stmt;

  Set<String> get keys => {
    for (final r in [...rounds, ...extraRounds]) ...r.keys,
  };

  /// The lines of [key] in the main rounds, then the extra ones.
  List<BenchLine> linesOf(String key) => [
    for (final r in [...rounds, ...extraRounds])
      if (r[key] != null) r[key]!,
  ];

  /// How many extra rounds hold [key].
  int extraCount(String key) => extraRounds.where((r) => r[key] != null).length;

  /// Names of the main rounds that lack [key].
  List<String> missingIn(String key) => [
    for (var i = 0; i < rounds.length; i++)
      if (rounds[i][key] == null) main[i].path,
  ];
}

/// The comparison of one statement.
class Row {
  Row(this.key);
  final String key;
  double? beforeWarm, afterWarm, beforeCold, afterCold;

  /// Both clocks of the warm time, for the table (null: not measured).
  double? wallBefore, wallAfter, cpuBefore, cpuAfter;

  /// The clock the verdict is judged on: `cpu` or `wall`.
  String clock = 'wall';
  double spreadBefore = 0, spreadAfter = 0;
  int? rowsBefore, rowsAfter;
  final failures = <String>[];
  bool noisy = false;

  /// A side has one round only: noise cannot be computed.
  bool oneRound = false;
  bool check = false;
  bool info = false;

  /// null = digests not compared (different shapes).
  bool? sameRows;
  bool planChanged = false;

  double get ratio => beforeWarm == null || afterWarm == null || beforeWarm == 0
      ? double.infinity
      : afterWarm! / beforeWarm!;

  bool get failed => failures.isNotEmpty;
}

/// Compares [before] and [after]. Digests of a statement are compared only
/// when both sides are the same shape (`sameShape`); otherwise the row counts
/// are, and a difference over 2 % on 50 rows or more fails (a write path is
/// only shown: its row count is its input).
List<Row> compare(Side before, Side after, {required bool sameShape}) {
  final rows = <Row>[];
  for (final key in {...before.keys, ...after.keys}) {
    final row = Row(key);
    rows.add(row);
    var gone = false;
    for (final (name, side) in [('before', before), ('after', after)]) {
      final missing = side.missingIn(key);
      if (side.linesOf(key).isEmpty || missing.length == side.rounds.length) {
        row.failures.add('missing $name');
        gone = true;
      } else {
        for (final path in missing) {
          row.failures.add('missing $name in $path');
        }
      }
    }
    if (gone) continue;
    final b = before.linesOf(key);
    final a = after.linesOf(key);
    final stmt = key.split('@').first;
    // Two shapes: the folder statements read the local rows only, which
    // differ by the shapes' own sizes; S0 gates them.
    final folder =
        !sameShape && (stmt.contains('.folder.') || stmt == 'folderRows.local');
    final limit = folder ? null : limitFor(stmt);
    // CPU time of the thread when every round on both sides has it (waiting
    // for other processes is not the query's cost), else wall time.
    final cpu = [...b, ...a].every((l) => l.warmCpuMs != null);
    final coldCpu = [
      ...b,
      ...a,
    ].every((l) => l.coldMs == null || l.coldCpuMs != null);
    row.clock = cpu ? 'cpu' : 'wall';
    double warm(BenchLine l) => cpu ? l.warmCpuMs! : l.warmMs;
    double? cold(BenchLine l) => coldCpu ? l.coldCpuMs : l.coldMs;
    final bw = [for (final l in b) warm(l)];
    final aw = [for (final l in a) warm(l)];
    row.beforeWarm = best(bw);
    row.afterWarm = best(aw);
    row.oneRound = b.length < 2 || a.length < 2;
    row.spreadBefore = spreadPct(bw);
    row.spreadAfter = spreadPct(aw);
    row.wallBefore = best([for (final l in b) l.warmMs]);
    row.wallAfter = best([for (final l in a) l.warmMs]);
    if (cpu) {
      row.cpuBefore = best([for (final l in b) l.warmCpuMs!]);
      row.cpuAfter = best([for (final l in a) l.warmCpuMs!]);
    }
    final bc = [for (final l in b) ?cold(l)];
    final ac = [for (final l in a) ?cold(l)];
    if (bc.isNotEmpty && ac.isNotEmpty) {
      row.beforeCold = best(bc);
      row.afterCold = best(ac);
    }
    if (limit == null) {
      row.info = true;
    } else {
      if (!limit.allows(row.beforeWarm!, row.afterWarm!)) {
        row.failures.add('warm over the limit');
      }
      if (row.beforeCold != null &&
          !limit.allows(row.beforeCold!, row.afterCold!)) {
        row.failures.add('cold over the limit');
      }
      // A write path's disk waits are not in CPU time: when only wall is over
      // the limit, somebody must look.
      final wallOver =
          stmt.startsWith('write.') &&
          row.clock == 'cpu' &&
          !limit.allows(row.wallBefore!, row.wallAfter!);
      row.noisy =
          wallOver ||
          limit.noisy(bw) ||
          limit.noisy(aw) ||
          limit.noisy(bc) ||
          limit.noisy(ac);
    }
    final bd = {for (final l in b) '${l.rows}/${l.digest}'};
    final ad = {for (final l in a) '${l.rows}/${l.digest}'};
    row.rowsBefore = b.first.rows;
    row.rowsAfter = a.first.rows;
    if (bd.length > 1 || ad.length > 1) {
      row.sameRows = false;
      row.failures.add('rows differ between rounds');
    } else if (sameShape) {
      row.sameRows = bd.single == ad.single;
      if (row.sameRows == false) {
        row.failures.add('rows differ: ${bd.single} vs ${ad.single}');
      }
    } else if (limit != null && !stmt.startsWith('write.')) {
      final hi = math.max(row.rowsBefore!, row.rowsAfter!);
      final diff = (row.rowsBefore! - row.rowsAfter!).abs();
      if (hi >= 50 && diff / hi > 0.02) {
        row.failures.add('row counts ${row.rowsBefore} vs ${row.rowsAfter}');
      }
    }
    row.planChanged = before.plans[key] != after.plans[key];
    // Under 2 ms the +0.2 ms rule lets a lost index pass: look at it.
    row.check =
        limit != null &&
        row.planChanged &&
        row.beforeWarm! < Limit.floorBelowMs &&
        row.ratio > 1.5;
  }
  rows.sort((x, y) {
    if (x.failed != y.failed) return x.failed ? -1 : 1;
    return y.ratio.compareTo(x.ratio);
  });
  return rows;
}

/// What the control statements of one part say about the machine.
typedef Drift = ({double? warm, double? cold, int count});

/// How much the control statements of each of [parts] moved between the two
/// sides: the median of their best-round ratios, warm and cold. A part with
/// no control has `count` 0. A value outside 0.97-1.03 means the machine was
/// not the same on both sides.
Map<String, Drift> controlDrift(
  List<Row> rows, {
  required bool sameShape,
  required Set<String> parts,
}) {
  final warm = {for (final p in parts) p: <double>[]};
  final cold = {for (final p in parts) p: <double>[]};
  for (final r in rows) {
    final id = r.key.split('@').first;
    final part = partOf(id);
    if (!id.contains('control.') || r.beforeWarm == null) continue;
    if (!warm.containsKey(part)) continue;
    // Two shapes: the read controls that depend on the local rows are left out.
    if (!sameShape && part == 'read' && !id.startsWith('control.play')) {
      continue;
    }
    if (r.beforeWarm! > 0) warm[part]!.add(r.afterWarm! / r.beforeWarm!);
    if (r.beforeCold != null && r.beforeCold! > 0) {
      cold[part]!.add(r.afterCold! / r.beforeCold!);
    }
  }
  return {
    for (final p in parts)
      p: (
        warm: warm[p]!.isEmpty ? null : median(warm[p]!),
        cold: cold[p]!.isEmpty ? null : median(cold[p]!),
        count: warm[p]!.length,
      ),
  };
}

/// Whether the controls say the machine differed between the sides, or a
/// part has none (nothing then tells a slow baseline from a fast one).
bool controlsMoved(Map<String, Drift> drift) => drift.values.any(
  (d) =>
      d.count == 0 ||
      [d.warm, d.cold].any((v) => v != null && (v < 0.97 || v > 1.03)),
);
