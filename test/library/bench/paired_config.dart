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
    this.scanFiles = defaultScanFiles,
    this.commit,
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

  /// Files the scan chain writes at dump time (`BENCH_SCAN_FILES`), so that
  /// at least [minPairs] pairs of it fit in a reasonable time.
  final int scanFiles;

  /// `BENCH_COMMIT`: a label saved in the dump and printed by the replay.
  final String? commit;

  /// Even, so both orders (before first, after first) have the same count.
  static const defaultPairs = 16;
  static const defaultScanFiles = 2000;

  bool get dumps => dumpDir != null;
  bool get replays => beforeDir != null && afterDir != null;

  static const _defDump = String.fromEnvironment('BENCH_DUMP');
  static const _defBefore = String.fromEnvironment('BENCH_BEFORE');
  static const _defAfter = String.fromEnvironment('BENCH_AFTER');
  static const _defPairs = String.fromEnvironment('BENCH_PAIRS');
  static const _defScan = String.fromEnvironment('BENCH_SCAN_FILES');
  static const _defCommit = String.fromEnvironment('BENCH_COMMIT');

  factory PairedConfig.fromEnvironment() {
    final env = Platform.environment;
    String? pick(String name, String define) {
      final v = env[name];
      final r = v == null || v.isEmpty ? define : v;
      return r.isEmpty ? null : r;
    }

    final pairsText = pick('BENCH_PAIRS', _defPairs);
    final asked = pairsText == null ? defaultPairs : int.tryParse(pairsText);
    if (asked == null || asked < 9) {
      throw ArgumentError.value(
        pairsText,
        'BENCH_PAIRS',
        'a number, 9 or more (made even)',
      );
    }
    final scanText = pick('BENCH_SCAN_FILES', _defScan);
    final scanFiles = scanText == null
        ? defaultScanFiles
        : int.tryParse(scanText);
    if (scanFiles == null || scanFiles < 1) {
      throw ArgumentError.value(scanText, 'BENCH_SCAN_FILES', 'a number');
    }
    return PairedConfig(
      bench: BenchConfig.fromEnvironment(),
      dumpDir: pick('BENCH_DUMP', _defDump),
      beforeDir: pick('BENCH_BEFORE', _defBefore),
      afterDir: pick('BENCH_AFTER', _defAfter),
      pairs: asked.isOdd ? asked + 1 : asked,
      scanFiles: scanFiles,
      commit: pick('BENCH_COMMIT', _defCommit),
    );
  }

  static const skipMessage =
      'set BENCH_DUMP=<dir> (dump) or BENCH_BEFORE and BENCH_AFTER (replay); '
      'on the phone the same names as --dart-define';
}
