import 'package:integration_test/integration_test.dart';

import '../test/library/bench/bench_config.dart';
import '../test/library/bench/library_predicate_bench_test.dart';

/// Phone entry point of the visible-track predicate bench: the same body as
/// `test/library/bench/library_predicate_bench_test.dart`. There are no
/// environment variables on the phone, so the switches are build-time
/// defines of the same names:
/// `--dart-define=BENCH=true [--dart-define=BENCH_SHAPE=S0]
/// [--dart-define=BENCH_PART=read|write|scan] [--dart-define=BENCH_TRACKS=100000]`.
/// Without `BENCH` it is skipped. It uses its own database file under the
/// system temp directory, never the app's data, and prints one line per
/// statement.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerLibraryPredicateBench(BenchConfig.fromEnvironment());
}
