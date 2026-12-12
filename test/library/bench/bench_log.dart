// Reading the lines a bench run prints. Plain Dart (dart:convert only): the
// compare script runs without Flutter.
import 'dart:convert';

/// One `BENCH stmt=` line.
class BenchLine {
  BenchLine({
    required this.stmt,
    required this.shape,
    required this.warmMs,
    required this.coldMs,
    this.warmCpuMs,
    this.coldCpuMs,
    required this.rows,
    required this.digest,
  });

  final String stmt;
  final String shape;
  final double warmMs;
  final double? coldMs;

  /// CPU time of the thread, when the run could read it.
  final double? warmCpuMs;
  final double? coldCpuMs;
  final int rows;
  final String digest;

  String get key => '$stmt@$shape';
}

/// The `BENCH end` line of one part of one shape.
class EndLine {
  EndLine(this.part, this.shape, this.records, this.problems, this.only);

  final String part;
  final String shape;
  final int records;
  final int problems;
  final List<String> only;
}

/// What one log holds.
class ParsedLog {
  ParsedLog(this.path);

  final String path;
  final lines = <BenchLine>[];
  final ends = <EndLine>[];

  /// The test runner reported a failed test.
  bool failedRun = false;

  /// `stmt@shape` -> plan text (parts joined in order; an alias resolved to
  /// the plan of the statement it shares).
  final plans = <String, String>{};

  Set<String> get parts => {for (final e in ends) e.part};
  Set<String> get only => {for (final e in ends) ...e.only};
}

final _benchRe = RegExp(
  r'BENCH stmt=(\S+) shape=(\S+)(?: kind=\w+)? warm_ms=(\S+) cold_ms=(\S+)'
  r'(?: warm_cpu_ms=(\S+) cold_cpu_ms=(\S+))? rows=(\d+) digest=(\S+)',
);
final _endRe = RegExp(
  r'BENCH end part=(\S+) shape=(\S+) records=(\d+) problems=(\d+)'
  r'(?: only=(\S+))?',
);
final _planRe = RegExp(
  r'PLAN stmt=(\S+) shape=(\S+)(?: part=(\d+)/(\d+))? '
  r'(?:plan=(.*)|alias_of=(\S+))$',
);

double? _num(String? v) => v == null || v == '-' ? null : double.parse(v);

/// The part a statement id belongs to: the scan paths, the other write
/// paths, everything else is a read.
String partOf(String stmt) {
  if (stmt.startsWith('scan.')) return 'scan';
  if (stmt == 'write.scanInsert' || stmt == 'write.scanReread') return 'scan';
  return stmt.startsWith('write.') ? 'write' : 'read';
}

/// Reads the lines of [text], wherever they sit in a line (a phone log has a
/// prefix).
ParsedLog parseLog(String text, {String path = 'log'}) {
  final log = ParsedLog(path);
  final parts = <String, Map<int, String>>{};
  final aliases = <String, String>{};
  for (final line in const LineSplitter().convert(text)) {
    if (line.contains('Some tests failed.')) log.failedRun = true;
    final e = _endRe.firstMatch(line);
    if (e != null) {
      log.ends.add(
        EndLine(
          e[1]!,
          e[2]!,
          int.parse(e[3]!),
          int.parse(e[4]!),
          e[5] == null ? const [] : e[5]!.split(','),
        ),
      );
      continue;
    }
    final b = _benchRe.firstMatch(line);
    if (b != null) {
      log.lines.add(
        BenchLine(
          stmt: b[1]!,
          shape: b[2]!,
          warmMs: double.parse(b[3]!),
          coldMs: _num(b[4]),
          warmCpuMs: _num(b[5]),
          coldCpuMs: _num(b[6]),
          rows: int.parse(b[7]!),
          digest: b[8]!,
        ),
      );
      continue;
    }
    final p = _planRe.firstMatch(line);
    if (p != null) {
      final key = '${p[1]}@${p[2]}';
      if (p[6] != null) {
        aliases[key] = '${p[6]}@${p[2]}';
      } else {
        (parts[key] ??= {})[int.tryParse(p[3] ?? '') ?? 1] = p[5]!;
      }
    }
  }
  for (final e in parts.entries) {
    final order = e.value.keys.toList()..sort();
    log.plans[e.key] = [for (final k in order) e.value[k]].join();
  }
  for (final e in aliases.entries) {
    final plan = log.plans[e.value];
    if (plan != null) log.plans[e.key] = plan;
  }
  return log;
}

/// What is wrong with [log] as evidence of a finished run; empty when it is
/// whole: every part ended, no problems, and the records of each end line are
/// the lines that were parsed (a cut or thinned log does not match).
List<String> checkLog(ParsedLog log) {
  if (log.ends.isEmpty) return ['no "BENCH end" line (run cut off or failed)'];
  if (log.failedRun) return ['the run reports "Some tests failed."'];
  final seen = <String, Set<String>>{};
  for (final l in log.lines) {
    seen.putIfAbsent('${partOf(l.stmt)}@${l.shape}', () => {}).add(l.stmt);
  }
  final out = <String>[];
  for (final e in log.ends) {
    if (e.problems != 0) {
      out.add('${e.part} ${e.shape}: ${e.problems} problems reported');
    }
    final n = seen['${e.part}@${e.shape}']?.length ?? 0;
    if (n != e.records) {
      out.add(
        '${e.part} ${e.shape}: end line says ${e.records} records, '
        'found $n',
      );
    }
  }
  return out;
}
