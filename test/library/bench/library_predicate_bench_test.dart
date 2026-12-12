import 'package:flutter_test/flutter_test.dart';

import 'bench_config.dart';
import 'bench_output.dart';
import 'library_predicate_bench.dart';
import 'library_write_bench.dart';

/// Local benchmark of every statement that reads the "visible library track"
/// predicate, and of the write paths that maintain it. Not a CI gate: it
/// prints `BENCH` / `PLAN` lines (and a `BENCH end` line per part) for
/// `compare_bench.dart` and asserts only that every case ran and found rows. The `control.*`
/// statements read no `tracks` column: `compare_bench` uses them to tell a
/// slow machine from a slow change. Rounds of this bench are the quick look
/// and give the write totals; the paired replay (`paired_bench_test.dart`)
/// decides whether a limit is kept.
///
/// ```
/// BENCH=1 flutter test test/library/bench/library_predicate_bench_test.dart
/// ```
/// Switches: `BENCH_SHAPE` (S0 default, S0-105k, S1, all), `BENCH_PART` (read,
/// write, scan, all; `all` includes the scan, minutes long), `BENCH_TRACKS`
/// (local row count instead of 100 000, scaling the rest), `BENCH_ONLY`
/// (comma list of id prefixes, `#n` for one statement of a case: rerun some
/// statements only; a part that selects nothing is a problem). CI has no `BENCH`
/// and skips it. The phone runs `integration_test/library_predicate_bench_test.dart`.
void main() {
  registerLibraryPredicateBench(BenchConfig.fromEnvironment());
}

/// Registers the read, write and scan tests; shared with the phone entry
/// point.
void registerLibraryPredicateBench(BenchConfig config) {
  final skip = config.enabled ? false : BenchConfig.skipMessage;
  const timeout = Timeout(Duration(hours: 3));

  void part(
    String title,
    bool enabled,
    Future<List<String>> Function(BenchConfig, BenchOutput) run,
  ) {
    test(
      title,
      () async {
        if (!enabled) return;
        final problems = await run(config, BenchOutput());
        expect(problems, isEmpty, reason: problems.join('\n'));
      },
      skip: skip,
      timeout: timeout,
    );
  }

  part(
    'reads: every statement of the visible-track predicate',
    config.reads,
    runReadBench,
  );
  part(
    'writes: hide, duplicates, saved queue, playlist',
    config.writes,
    runWriteBench,
  );
  part(
    'scan: first insert and re-read of the library',
    config.scans,
    runScanBench,
  );
}
