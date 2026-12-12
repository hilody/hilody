// Compares the `BENCH` / `PLAN` lines of rounds run before and after a
// change. Plain Dart (dart:io, dart:convert, dart:math), so it runs without
// Flutter:
//
//   dart test/library/bench/compare_bench.dart \
//     --before a.log,b.log,c.log --after d.log,e.log,f.log \
//     [--before-shape S0-105k --after-shape S1] [--md out.md]
//
// One log is one round (a Linux run, or the phone's run.log: lines may carry
// a prefix, the lines are found anywhere in them). Per statement it takes the
// median over the rounds of each round's median, for warm and for cold, and
// prints a markdown table, worst warm ratio first. Exit code 1 when a warm
// time is over its limit, a statement is missing on one side, or the rows
// differ (same shape on both sides only).
//
// Limits (warm decides; cold is judged by the same limits in its own column
// and reported, but does not set the exit code):
//   reads and other writes: +10 %;  scan insert / re-read: +5 %;
//   source hide / unhide and duplicate hiding: +25 %;  saved queue: +10 %.
//   A baseline under 2 ms is judged by +0.2 ms instead (timer noise).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

/// One `BENCH` line.
class BenchLine {
  BenchLine({
    required this.stmt,
    required this.shape,
    required this.warmMs,
    required this.coldMs,
    required this.rows,
    required this.digest,
  });

  final String stmt;
  final String shape;
  final double warmMs;
  final double? coldMs;
  final int rows;
  final String digest;
}

/// What one log holds.
class ParsedLog {
  final lines = <BenchLine>[];

  /// `stmt@shape` -> plan text (parts joined in order).
  final plans = <String, String>{};
}

final _benchRe = RegExp(
  r'BENCH stmt=(\S+) shape=(\S+)(?: kind=\w+)? warm_ms=(\S+) cold_ms=(\S+) '
  r'rows=(\d+) digest=(\S+)',
);
final _planRe = RegExp(
  r'PLAN stmt=(\S+) shape=(\S+)(?: part=(\d+)/(\d+))? plan=(.*)$',
);

/// Reads the `BENCH` and `PLAN` lines of [text], wherever they sit in a line.
ParsedLog parseLog(String text) {
  final log = ParsedLog();
  final parts = <String, Map<int, String>>{};
  for (final line in const LineSplitter().convert(text)) {
    final b = _benchRe.firstMatch(line);
    if (b != null) {
      log.lines.add(
        BenchLine(
          stmt: b[1]!,
          shape: b[2]!,
          warmMs: double.parse(b[3]!),
          coldMs: b[4] == '-' ? null : double.parse(b[4]!),
          rows: int.parse(b[5]!),
          digest: b[6]!,
        ),
      );
      continue;
    }
    final p = _planRe.firstMatch(line);
    if (p != null) {
      final key = '${p[1]}@${p[2]}';
      (parts[key] ??= {})[int.tryParse(p[3] ?? '') ?? 1] = p[5]!;
    }
  }
  for (final e in parts.entries) {
    final order = e.value.keys.toList()..sort();
    log.plans[e.key] = [for (final k in order) e.value[k]].join();
  }
  return log;
}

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
}

/// The limit of statement [stmt].
Limit limitFor(String stmt) {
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

/// Spread of the rounds as a share of their median, in percent.
double spreadPct(List<double> v) {
  if (v.length < 2) return 0;
  final m = median(v);
  if (m == 0) return 0;
  return (v.reduce(math.max) - v.reduce(math.min)) / m * 100;
}

/// Every round of one side, keyed by statement.
class Side {
  Side(List<ParsedLog> logs, String? shape) {
    for (final log in logs) {
      final round = <String, BenchLine>{};
      for (final l in log.lines) {
        if (shape != null && l.shape != shape) continue;
        round[_key(l.stmt, l.shape, shape)] = l;
      }
      rounds.add(round);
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

  final rounds = <Map<String, BenchLine>>[];
  final plans = <String, String>{};

  static String _key(String stmt, String shape, String? filter) =>
      filter == null ? '$stmt@$shape' : stmt;

  Set<String> get keys => {for (final r in rounds) ...r.keys};

  List<BenchLine> linesOf(String key) => [
    for (final r in rounds)
      if (r[key] != null) r[key]!,
  ];
}

/// The comparison of one statement.
class Row {
  Row(this.key);
  final String key;
  double? beforeWarm, afterWarm, beforeCold, afterCold;
  double spreadBefore = 0, spreadAfter = 0;
  bool missing = false;
  String? missingNote;

  /// null = not compared (different shapes), true = same rows and digest.
  bool? sameRows;
  String? rowsNote;
  bool planChanged = false;
  bool warmOk = true;
  bool? coldOk;

  double get ratio => beforeWarm == null || afterWarm == null || beforeWarm == 0
      ? double.infinity
      : afterWarm! / beforeWarm!;

  bool get failed => missing || sameRows == false || !warmOk;
}

/// Compares [before] and [after]. The digests of a statement are compared
/// only when both sides are the same shape (`sameShape`).
List<Row> compare(Side before, Side after, {required bool sameShape}) {
  final rows = <Row>[];
  for (final key in {...before.keys, ...after.keys}) {
    final row = Row(key);
    final b = before.linesOf(key);
    final a = after.linesOf(key);
    if (b.isEmpty || a.isEmpty) {
      row
        ..missing = true
        ..missingNote = b.isEmpty ? 'missing before' : 'missing after';
      rows.add(row);
      continue;
    }
    final stmt = key.split('@').first;
    final limit = limitFor(stmt);
    row.beforeWarm = median([for (final l in b) l.warmMs]);
    row.afterWarm = median([for (final l in a) l.warmMs]);
    row.spreadBefore = spreadPct([for (final l in b) l.warmMs]);
    row.spreadAfter = spreadPct([for (final l in a) l.warmMs]);
    row.warmOk = limit.allows(row.beforeWarm!, row.afterWarm!);
    final bc = [for (final l in b) ?l.coldMs];
    final ac = [for (final l in a) ?l.coldMs];
    if (bc.isNotEmpty && ac.isNotEmpty) {
      row.beforeCold = median(bc);
      row.afterCold = median(ac);
      row.coldOk = limit.allows(row.beforeCold!, row.afterCold!);
    }
    final digests = {
      for (final l in [...b, ...a]) '${l.rows}/${l.digest}',
    };
    final bd = {for (final l in b) '${l.rows}/${l.digest}'};
    final ad = {for (final l in a) '${l.rows}/${l.digest}'};
    if (bd.length > 1 || ad.length > 1) {
      row
        ..sameRows = false
        ..rowsNote = 'rows differ between rounds';
    } else if (sameShape) {
      row.sameRows = digests.length == 1;
      if (digests.length != 1) {
        row.rowsNote = '${bd.single} vs ${ad.single}';
      }
    }
    row.planChanged = before.plans[key] != after.plans[key];
    rows.add(row);
  }
  rows.sort((x, y) {
    if (x.missing != y.missing) return x.missing ? -1 : 1;
    return y.ratio.compareTo(x.ratio);
  });
  return rows;
}

String _ms(double? v) => v == null ? '-' : v.toStringAsFixed(3);
String _ratio(Row r) =>
    r.missing || r.ratio.isInfinite ? '-' : 'x${r.ratio.toStringAsFixed(2)}';

/// The markdown report of [rows].
String renderMarkdown(
  List<Row> rows, {
  required int beforeRounds,
  required int afterRounds,
}) {
  final out = StringBuffer()
    ..writeln('Rounds: $beforeRounds before, $afterRounds after.')
    ..writeln()
    ..writeln(
      '| statement | before ms | after ms | ratio | spread % b / a | '
      'rows+digest | plan | warm | cold before | cold after | cold |',
    )
    ..writeln('|---|---:|---:|---:|---|---|---|---|---:|---:|---|');
  for (final r in rows) {
    if (r.missing) {
      out.writeln('| ${r.key} | | | | | | | FAIL ${r.missingNote} | | | |');
      continue;
    }
    final same = r.sameRows == null
        ? 'n/a'
        : r.sameRows!
        ? 'same'
        : 'DIFFERENT${r.rowsNote == null ? '' : ' (${r.rowsNote})'}';
    out.writeln(
      '| ${r.key} | ${_ms(r.beforeWarm)} | ${_ms(r.afterWarm)} | '
      '${_ratio(r)} | ${r.spreadBefore.toStringAsFixed(0)} / '
      '${r.spreadAfter.toStringAsFixed(0)} | $same | '
      '${r.planChanged ? 'changed' : 'same'} | '
      '${r.warmOk && r.sameRows != false ? 'ok' : 'FAIL'} | '
      '${_ms(r.beforeCold)} | ${_ms(r.afterCold)} | '
      '${r.coldOk == null
          ? '-'
          : r.coldOk!
          ? 'ok'
          : 'over'} |',
    );
  }
  final failed = rows.where((r) => r.failed).length;
  final coldOver = rows.where((r) => r.coldOk == false).length;
  out
    ..writeln()
    ..writeln(
      '${rows.length} statements, $failed failed, $coldOver over the limit '
      'when cold, ${rows.where((r) => r.planChanged).length} with a changed '
      'plan.',
    );
  return out.toString();
}

ParsedLog _read(String path) => parseLog(File(path).readAsStringSync());

/// Command line entry; returns the exit code.
int run(List<String> args) {
  String? opt(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  List<String> files(String name) =>
      (opt(name) ?? '').split(',').where((s) => s.isNotEmpty).toList();
  final beforeFiles = files('--before');
  final afterFiles = files('--after');
  if (beforeFiles.isEmpty || afterFiles.isEmpty) {
    stderr.writeln(
      'usage: dart compare_bench.dart --before a.log,b.log --after c.log,d.log '
      '[--before-shape S] [--after-shape S] [--md out.md]',
    );
    return 2;
  }
  final beforeShape = opt('--before-shape');
  final afterShape = opt('--after-shape');
  final before = Side([for (final f in beforeFiles) _read(f)], beforeShape);
  final after = Side([for (final f in afterFiles) _read(f)], afterShape);
  final rows = compare(before, after, sameShape: beforeShape == afterShape);
  final md = renderMarkdown(
    rows,
    beforeRounds: beforeFiles.length,
    afterRounds: afterFiles.length,
  );
  stdout.write(md);
  final mdPath = opt('--md');
  if (mdPath != null) File(mdPath).writeAsStringSync(md);
  return rows.isEmpty || rows.any((r) => r.failed) ? 1 : 0;
}

void main(List<String> args) => exit(run(args));
