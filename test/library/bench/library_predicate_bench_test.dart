import 'package:flutter_test/flutter_test.dart';

import 'bench_config.dart';
import 'library_predicate_bench.dart';
import 'library_write_bench.dart';

/// Local benchmark of every statement that reads the "visible library track"
/// predicate, and of the write paths that maintain it. Not a CI gate: it
/// prints `BENCH` / `PLAN` lines for `compare_bench.dart` and asserts only
/// that every case ran and found rows.
///
/// ```
/// BENCH=1 flutter test test/library/bench/library_predicate_bench_test.dart
/// ```
/// `BENCH_SHAPE` (S0 default, S0-105k, S1, all), `BENCH_PART` (read, write,
/// scan, all), `BENCH_TRACKS` (local row count instead of 100 000, scaling the
/// rest), `BENCH_OUT` (JSON file). CI has no `BENCH` and skips it. The phone
/// runs `integration_test/library_predicate_bench_test.dart`.
void main() {
  registerLibraryPredicateBench(BenchConfig.fromEnvironment());
}

/// Registers the read and write tests; shared with the phone entry point.
void registerLibraryPredicateBench(BenchConfig config) {
  final skip = config.enabled ? false : BenchConfig.skipMessage;
  const timeout = Timeout(Duration(hours: 3));

  test(
    'reads: every statement of the visible-track predicate',
    () async {
      if (!config.reads) return;
      final out = BenchOutput(config);
      try {
        final problems = await runReadBench(config, out);
        expect(problems, isEmpty, reason: problems.join('\n'));
      } finally {
        out.flush();
      }
    },
    skip: skip,
    timeout: timeout,
  );

  test(
    'writes: scan, hide, duplicates, saved queue, playlist',
    () async {
      if (!config.writes) return;
      final out = BenchOutput(config);
      try {
        final problems = await runWriteBench(config, out);
        expect(problems, isEmpty, reason: problems.join('\n'));
      } finally {
        out.flush();
      }
    },
    skip: skip,
    timeout: timeout,
  );
}
