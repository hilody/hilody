import 'package:integration_test/integration_test.dart';

import '../test/library/bench/paired_bench_test.dart';
import '../test/library/bench/paired_config.dart';

/// Phone entry point of the paired replay (`test/library/bench/
/// paired_bench_test.dart` explains the method). The phone only replays; the
/// dumps are made on the laptop. There are no environment variables on the
/// phone, so the switches are compile-time defines of the same names:
/// `BENCH_BEFORE`, `BENCH_AFTER` (directories), `BENCH_PAIRS`, `BENCH_ONLY`,
/// and `BENCH=true`.
///
/// The app cannot read the laptop's files, so push the two dumps to a
/// shell-readable directory first and make them readable by the app (never
/// into the app's data):
/// ```
/// D=/data/local/tmp/hilody-bench
/// adb -s <serial> shell "rm -rf $D && mkdir -p $D"
/// adb -s <serial> push /tmp/pair/before $D/before
/// adb -s <serial> push /tmp/pair/after $D/after
/// adb -s <serial> shell "chmod 755 $D $D/before $D/after && chmod 644 $D/before/* $D/after/*"
/// ```
/// Then compile once and run (scripts in
/// `/home/hieunm/dev/apps/hilody/.claude/scripts`):
/// ```
/// .claude/scripts/it-prepare.sh <ref> android library_paired_bench_test.dart \
///   --dart-define=BENCH=true \
///   --dart-define=BENCH_BEFORE=/data/local/tmp/hilody-bench/before \
///   --dart-define=BENCH_AFTER=/data/local/tmp/hilody-bench/after
/// .claude/scripts/it-run.sh --timeout 10800 <artifact dir>
/// ```
/// The app copies both directories into its own temp directory and replays
/// there; if a directory is unreadable the test fails and says what to push
/// or chmod. A debug app runs much slower than a release one, so the ratios
/// are what counts, not the milliseconds; the lines are paced for logcat like
/// the other benches. A killed run leaves its `hilody-bench-pair-*` temp
/// directory behind. With the extra pairs a full replay can pass the 3 hour
/// limit: run it in parts with `--dart-define=BENCH_ONLY=<id prefixes>`
/// (reads, then `write`). Make the dumps with a small `BENCH_SCAN_FILES` for
/// the phone; the share in the dump is the laptop's.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  registerPairedBench(PairedConfig.fromEnvironment());
}
