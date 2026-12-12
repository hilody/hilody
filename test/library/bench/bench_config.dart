import 'dart:io';

import 'library_scale_fixture.dart';

/// Which part of the bench runs. `all` is all three.
enum BenchPart { read, write, scan, all }

/// The bench switches. On Linux they are environment variables; the phone has
/// none, so the same names are read from `--dart-define` as well.
class BenchConfig {
  const BenchConfig({
    required this.enabled,
    required this.shapes,
    required this.explicitShape,
    required this.part,
    required this.scale,
    this.only = const [],
  });

  final bool enabled;
  final List<LibraryShape> shapes;

  /// One shape was asked for by name (not `all`): it must run.
  final bool explicitShape;
  final BenchPart part;

  /// Multiplies every row count (`BENCH_TRACKS` / 100 000).
  final double scale;

  /// Id prefixes: only the statements whose id starts with one of them run
  /// (a rerun of some statements); empty runs everything.
  final List<String> only;

  bool get reads => part == BenchPart.read || part == BenchPart.all;
  bool get writes => part == BenchPart.write || part == BenchPart.all;
  bool get scans => part == BenchPart.scan || part == BenchPart.all;

  /// Whether the case or write group [id] is part of this run. A pattern
  /// matches both ways (`write.dupHiding` for a run asking for
  /// `write.dupHidingOn`), and `#2` of a pattern is dropped: it narrows the
  /// statements, not the case (see [selectsStatement]).
  bool selects(String id) =>
      only.isEmpty ||
      only.any((p) {
        final q = p.split('#').first;
        return id.startsWith(q) || q.startsWith(id);
      });

  /// Whether the statement or record [id] (`name#2` for the second statement
  /// of a case) is part of this run.
  bool selectsStatement(String id) => only.isEmpty || only.any(id.startsWith);

  static const _defBench = String.fromEnvironment('BENCH');
  static const _defShape = String.fromEnvironment('BENCH_SHAPE');
  static const _defPart = String.fromEnvironment('BENCH_PART');
  static const _defTracks = String.fromEnvironment('BENCH_TRACKS');
  static const _defOnly = String.fromEnvironment('BENCH_ONLY');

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
    final all = shapeName == 'all';
    final shapes = all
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
      explicitShape: !all,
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
      only: [
        for (final p in pick('BENCH_ONLY', _defOnly).split(','))
          if (p.trim().isNotEmpty) p.trim(),
      ],
    );
  }

  static const skipMessage =
      'set BENCH=1 (Linux) or --dart-define=BENCH=true (phone)';
}
