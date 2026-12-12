import 'dart:io';

import 'bench_config.dart';

/// One measured statement or write path.
class BenchRecord {
  BenchRecord({
    required this.stmt,
    required this.shape,
    required this.warmMs,
    this.coldMs,
    this.warmCpuMs,
    this.coldCpuMs,
    required this.rows,
    required this.digest,
    this.write = false,
    this.plan = const [],
    this.aliasOf,
  });

  final String stmt;
  final String shape;
  final double warmMs;
  final double? coldMs;

  /// CPU time of the thread (see `thread_clock.dart`); null when unknown.
  final double? warmCpuMs;
  final double? coldCpuMs;
  final int rows;
  final String digest;
  final bool write;
  final List<String> plan;

  /// Id of the record that sent the same statement (its plan is printed
  /// there only).
  final String? aliasOf;
}

/// Longest line printed; the phone's logcat cuts lines near 1000 characters.
const int maxLineChars = 900;

String _ms(double v) => v.toStringAsFixed(3);
String _opt(double? v) => v == null ? '-' : _ms(v);

/// The `BENCH` line of [r].
String benchLine(BenchRecord r) =>
    'BENCH stmt=${r.stmt} shape=${r.shape}${r.write ? ' kind=write' : ''} '
    'warm_ms=${_ms(r.warmMs)} cold_ms=${_opt(r.coldMs)} '
    'warm_cpu_ms=${_opt(r.warmCpuMs)} cold_cpu_ms=${_opt(r.coldCpuMs)} '
    'rows=${r.rows} digest=${r.digest}';

/// The `PLAN` lines of [r]: the plan rows joined with ` | `, cut into parts
/// (`part=k/n`) when one line would pass [maxLineChars]; one `alias_of` line
/// for a statement another record already printed the plan of.
List<String> planLines(BenchRecord r) {
  if (r.aliasOf != null) {
    return ['PLAN stmt=${r.stmt} shape=${r.shape} alias_of=${r.aliasOf}'];
  }
  final text = r.plan.join(' | ');
  final head = 'PLAN stmt=${r.stmt} shape=${r.shape} part=99/99 plan='.length;
  final room = maxLineChars - head;
  final parts = <String>[
    for (var i = 0; i < text.length || i == 0; i += room)
      text.substring(i, i + room > text.length ? text.length : i + room),
  ];
  return [
    for (var k = 0; k < parts.length; k++)
      'PLAN stmt=${r.stmt} shape=${r.shape} '
          '${parts.length > 1 ? 'part=${k + 1}/${parts.length} ' : ''}'
          'plan=${parts[k]}',
  ];
}

/// The last line of one part of one shape; `compare_bench` needs it in every
/// log and checks it against the lines it parsed.
String endLine(
  BenchPart part,
  String shape,
  int records,
  int problems,
  List<String> only,
) =>
    'BENCH end part=${part.name} shape=$shape records=$records '
    'problems=$problems${only.isEmpty ? '' : ' only=${only.join(',')}'}';

/// Prints the lines. On Android `print` goes through logcat, which drops
/// lines written faster than it reads (and one dropped line costs the whole
/// round), so 20 ms pass after every line there.
class BenchOutput {
  BenchOutput({void Function(String line)? printLine})
    : _print = printLine ?? _stdoutLine;

  final void Function(String) _print;

  static void _stdoutLine(String line) {
    // ignore: avoid_print
    print(line);
  }

  Future<void> line(String text) async {
    _print(text);
    if (Platform.isAndroid) {
      // logd drops lines written faster than it reads them.
      // reuse-ok: test-real-sleep: setup: paces the phone log so no line is lost; no check waits on it
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  /// All `BENCH` lines of [records], then their `PLAN` lines, then the end
  /// line of the part.
  Future<void> publish(
    List<BenchRecord> records, {
    required BenchConfig config,
    required BenchPart part,
    required String shape,
    required int problems,
  }) async {
    for (final r in records) {
      await line(benchLine(r));
    }
    for (final r in records) {
      if (r.plan.isEmpty && r.aliasOf == null) continue;
      for (final l in planLines(r)) {
        await line(l);
      }
    }
    await line(endLine(part, shape, records.length, problems, config.only));
  }
}
