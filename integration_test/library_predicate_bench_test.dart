import 'package:integration_test/integration_test.dart';

import '../test/library/bench/bench_config.dart';
import '../test/library/bench/library_predicate_bench_test.dart';

/// Phone entry point of the visible-track predicate bench: the same body as
/// `test/library/bench/library_predicate_bench_test.dart`. There are no
/// environment variables on the phone, so the switches are build-time
/// defines of the same names: `BENCH=true` (without it the test is skipped),
/// `BENCH_SHAPE` (S0, S0-105k, S1, all), `BENCH_PART` (read, write, scan, all;
/// `all` includes the scan, minutes long), `BENCH_TRACKS`, `BENCH_ONLY`.
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> android library_predicate_bench_test.dart \
///   --dart-define=BENCH=true --dart-define=BENCH_PART=read
/// .claude/scripts/it-run.sh --timeout 10800 <artifact dir>
/// ```
/// A run on the phone takes much longer than on Linux (a debug build): give
/// `it-run.sh` a long `--timeout` and run the parts one at a time. The script
/// empties `run.log` when it starts, so copy it after every round. A process
/// that is killed (timeout) leaves its `hilody-bench-*` directory in the
/// system temp directory. The test uses its own database file there, never
/// the app's data, and prints one line per statement; `compare_bench.dart`
/// needs the `BENCH end` line of every part, which a cut-off run lacks, and
/// `--expect read,write,scan` (the parts every log must hold).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerLibraryPredicateBench(BenchConfig.fromEnvironment());
}
