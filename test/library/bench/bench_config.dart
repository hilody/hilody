import 'dart:convert';
import 'dart:io';

import 'library_scale_fixture.dart';

/// Which part of the bench runs.
enum BenchPart { read, write, scan, all }

/// The bench switches. On Linux they are environment variables; the phone has
/// none, so the same names are read from `--dart-define` as well.
class BenchConfig {
  const BenchConfig({
    required this.enabled,
    required this.shapes,
    required this.part,
    required this.scale,
    this.outPath,
  });

  final bool enabled;
  final List<LibraryShape> shapes;
  final BenchPart part;

  /// Multiplies every row count (`BENCH_TRACKS` / 100 000).
  final double scale;
  final String? outPath;

  bool get reads => part != BenchPart.write;
  bool get writes => part == BenchPart.write || part == BenchPart.all;
  bool get scans => part == BenchPart.scan || part == BenchPart.all;

  static const _defBench = String.fromEnvironment('BENCH');
  static const _defShape = String.fromEnvironment('BENCH_SHAPE');
  static const _defPart = String.fromEnvironment('BENCH_PART');
  static const _defTracks = String.fromEnvironment('BENCH_TRACKS');
  static const _defOut = String.fromEnvironment('BENCH_OUT');

  /// Reads the switches; a value in the environment wins over a define.
  factory BenchConfig.fromEnvironment() {
    final env = Platform.environment;
    String pick(String name, String define) {
      final v = env[name];
      return v == null || v.isEmpty ? define : v;
    }

    final on = pick('BENCH', _defBench);
    final shapeName = pick('BENCH_SHAPE', _defShape);
    final partName = pick('BENCH_PART', _defPart);
    final tracks = int.tryParse(pick('BENCH_TRACKS', _defTracks));
    final out = pick('BENCH_OUT', _defOut);
    final shapes = shapeName == 'all'
        ? LibraryShape.all
        : [
            LibraryShape.named(shapeName.isEmpty ? 'S0' : shapeName) ??
                (throw ArgumentError.value(
                  shapeName,
                  'BENCH_SHAPE',
                  'S0, S0-105k, S1 or all',
                )),
          ];
    final scale = tracks == null || tracks <= 0 ? 1.0 : tracks / 100000;
    return BenchConfig(
      enabled: on == '1' || on == 'true',
      shapes: [for (final s in shapes) s.scaled(scale)],
      part: switch (partName) {
        '' || 'all' => BenchPart.all,
        'read' => BenchPart.read,
        'write' => BenchPart.write,
        'scan' => BenchPart.scan,
        _ => throw ArgumentError.value(
          partName,
          'BENCH_PART',
          'read|write|scan|all',
        ),
      },
      scale: scale,
      outPath: out.isEmpty ? null : out,
    );
  }

  static const skipMessage =
      'set BENCH=1 (Linux) or --dart-define=BENCH=true (phone)';
}

/// One measured statement or write path.
class BenchRecord {
  BenchRecord({
    required this.stmt,
    required this.shape,
    required this.warmMs,
    this.coldMs,
    required this.rows,
    required this.digest,
    this.write = false,
    this.plan = const [],
  });

  final String stmt;
  final String shape;
  final double warmMs;
  final double? coldMs;
  final int rows;
  final String digest;
  final bool write;
  final List<String> plan;

  Map<String, Object?> toJson() => {
    'stmt': stmt,
    'shape': shape,
    'kind': write ? 'write' : 'read',
    'warm_ms': warmMs,
    'cold_ms': coldMs,
    'rows': rows,
    'digest': digest,
    'plan': plan,
  };
}

/// Longest line printed; the phone's logcat cuts lines near 1000 characters.
const int maxLineChars = 900;

String _ms(double v) => v.toStringAsFixed(3);

/// The `BENCH` line of [r].
String benchLine(BenchRecord r) =>
    'BENCH stmt=${r.stmt} shape=${r.shape}${r.write ? ' kind=write' : ''} '
    'warm_ms=${_ms(r.warmMs)} cold_ms=${r.coldMs == null ? '-' : _ms(r.coldMs!)} '
    'rows=${r.rows} digest=${r.digest}';

/// The `PLAN` lines of [r]: the plan rows joined with ` | `, cut into parts
/// (`part=k/n`) when one line would pass [maxLineChars].
List<String> planLines(BenchRecord r) {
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

/// Prints each record as it is made and writes the JSON file at the end.
class BenchOutput {
  BenchOutput(this.config, {void Function(String line)? printLine})
    : _print = printLine ?? _stdoutLine;

  final BenchConfig config;
  final void Function(String) _print;
  final records = <BenchRecord>[];

  static void _stdoutLine(String line) {
    // ignore: avoid_print
    print(line);
  }

  void line(String text) => _print(text);

  void add(BenchRecord r) {
    records.add(r);
    _print(benchLine(r));
    if (r.plan.isNotEmpty) planLines(r).forEach(_print);
  }

  /// Writes every record to `BENCH_OUT` when it is set.
  void flush() {
    final path = config.outPath;
    if (path == null) return;
    File(path).writeAsStringSync(
      const JsonEncoder.withIndent(' ')
          .convert([for (final r in records) r.toJson()]),
    );
  }
}
