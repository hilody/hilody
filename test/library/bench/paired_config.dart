import 'dart:io';

import 'bench_config.dart';

/// Switches of the paired bench. Environment variables on Linux, the same
/// names as `--dart-define` on the phone (the environment wins).
class PairedConfig {
  const PairedConfig({
    required this.bench,
    this.dumpDir,
    this.beforeDir,
    this.afterDir,
    this.pairs = defaultPairs,
  });

  /// Shape, size (`BENCH_SHAPE`, `BENCH_TRACKS`) and `BENCH_ONLY`.
  final BenchConfig bench;

  /// `BENCH_DUMP`: write a dump of this commit there.
  final String? dumpDir;

  /// `BENCH_BEFORE` and `BENCH_AFTER`: replay the two dumps.
  final String? beforeDir;
  final String? afterDir;

  /// `BENCH_PAIRS`: before / after pairs per statement.
  final int pairs;

  static const defaultPairs = 15;

  bool get dumps => dumpDir != null;
  bool get replays => beforeDir != null && afterDir != null;

  static const _defDump = String.fromEnvironment('BENCH_DUMP');
  static const _defBefore = String.fromEnvironment('BENCH_BEFORE');
  static const _defAfter = String.fromEnvironment('BENCH_AFTER');
  static const _defPairs = String.fromEnvironment('BENCH_PAIRS');

  factory PairedConfig.fromEnvironment() {
    final env = Platform.environment;
    String? pick(String name, String define) {
      final v = env[name];
      final r = v == null || v.isEmpty ? define : v;
      return r.isEmpty ? null : r;
    }

    final pairsText = pick('BENCH_PAIRS', _defPairs);
    final pairs = pairsText == null ? defaultPairs : int.tryParse(pairsText);
    if (pairs == null || pairs < 3) {
      throw ArgumentError.value(
        pairsText,
        'BENCH_PAIRS',
        'a number, 3 or more',
      );
    }
    return PairedConfig(
      bench: BenchConfig.fromEnvironment(),
      dumpDir: pick('BENCH_DUMP', _defDump),
      beforeDir: pick('BENCH_BEFORE', _defBefore),
      afterDir: pick('BENCH_AFTER', _defAfter),
      pairs: pairs,
    );
  }

  static const skipMessage =
      'set BENCH_DUMP=<dir> (dump) or BENCH_BEFORE and BENCH_AFTER (replay); '
      'on the phone the same names as --dart-define';
}
