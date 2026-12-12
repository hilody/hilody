import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'bench_output.dart';
import 'paired_config.dart';
import 'paired_driver.dart';
import 'paired_dump.dart';

/// Paired replay: the benchmark that decides whether a schema change stays
/// within its limits. On a laptop the CPU clock moves 2-3x between runs, so
/// two separate runs (rounds + `compare_bench`) cannot resolve a +10 % limit.
/// Here each commit only DUMPS its seeded database and the real statements its
/// production code sends (reads, and the statements of each write chain);
/// then ONE process REPLAYS both dumps, alternating before / after execution
/// by execution, and takes the median of the paired ratios: every drift hits
/// both sides. Rounds + `compare_bench` stay as the quick look and for the
/// scan / write totals (Dart code included); this is the verdict.
///
/// Dump, once per commit (a checkout of that commit each; `BENCH_TRACKS`
/// scales the library, 100 000 by default; `BENCH_SHAPE` S0 default):
/// ```
/// BENCH_DUMP=/tmp/pair/before BENCH_TRACKS=100000 \
///   flutter test test/library/bench/paired_bench_test.dart
/// ```
/// A dump is `main.db` (checkpointed) and `statements.json` (format version,
/// shape, row counts, SQLite version, reads, write chains). Replay needs
/// neither commit's code:
/// ```
/// BENCH_BEFORE=/tmp/pair/before BENCH_AFTER=/tmp/pair/after \
///   flutter test test/library/bench/paired_bench_test.dart
/// ```
/// Optional: `BENCH_PAIRS` (default 15; a statement that is UNSURE is
/// measured again once with 3x as many), `BENCH_ONLY` (id prefixes). The
/// replay works on copies of the two database files in its own temp
/// directory (deleted at the end); the dumps are never changed. The same
/// directory twice is the A/A check and must pass. The phone replays through
/// `integration_test/library_paired_bench_test.dart`.
///
/// Output: one `PAIR id before_ms after_ms ratio=M q1=.. q3=.. [COLD ...]
/// pairs=N VERDICT` line (M is the median of the paired ratios) per statement, then a
/// summary (worst ten, failures, the median ratio of the control statements,
/// SQLite version, wall time). The test fails when a statement is over its
/// limit (`limitFor`), differs in rows or digest, exists on one side only,
/// or the dumps are not the same library. Verdicts: a statement under 2 ms is
/// judged by +0.2 ms on the medians; UNSURE (the limit lies between the first
/// and third quartile of the pairs and the median is within 3 points of it)
/// is measured again once with 3x the pairs and then decided by the median.
/// Cold pairs (a new connection, empty page cache) are at least 9.
///
/// Write chains time SQL only: the statements are replayed in a transaction
/// that is rolled back; Dart-side work (key and id generation) is not in the
/// time. `write.playlistAddRemote` has no limit. For `write.savedQueueLocal`,
/// `write.savedQueueRemote` and `write.playlistAddLocal` the limit is for the
/// whole write as the user feels it, so the dump also holds the time of that
/// step with Dart code included (median of 3 fresh runs) and the judgement is
/// (SQL after - SQL before) / whole write before, printed as `dart_share`
/// next to the SQL ratio. Without `BENCH_DUMP` or both replay directories the
/// tests are skipped (CI).
void main() {
  registerPairedBench(PairedConfig.fromEnvironment());
}

/// Registers the dump and the replay test; shared with the phone entry point.
void registerPairedBench(PairedConfig config) {
  const timeout = Timeout(Duration(hours: 3));
  test(
    'dump',
    () async {
      final dir = Directory(config.dumpDir!);
      // A dump of one commit is never mixed with an older one.
      if (dir.existsSync() && dir.listSync().isNotEmpty) {
        fail('${dir.path} is not empty: dump into a new directory');
      }
      final dump = await writePairedDump(dir, config.bench.shapes.single);
      await BenchOutput().line(
        'PAIR dumped ${dump.reads.length} reads, ${dump.chains.length} write '
        'chains, ${dump.counts} to ${dir.path}',
      );
    },
    skip: config.dumps ? false : PairedConfig.skipMessage,
    timeout: timeout,
  );
  test(
    'replay',
    () async {
      final failures = await runPairedReplay(config, BenchOutput());
      expect(failures, isEmpty, reason: failures.join('\n'));
    },
    skip: config.replays ? false : PairedConfig.skipMessage,
    timeout: timeout,
  );
}
