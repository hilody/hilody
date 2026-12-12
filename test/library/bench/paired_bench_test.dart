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
/// Optional: `BENCH_PAIRS` (default 16, made even, at least 10),
/// `BENCH_ONLY` (id prefixes), at dump time `BENCH_SCAN_FILES` (files the scan
/// chain writes, default 2000) and `BENCH_COMMIT` (a label printed by the
/// replay; the dump also holds a hash of its schema, and two dumps with the
/// same hash print "same schema: A/A"). The replay works on copies of the two
/// database files in its own temp directory (deleted at the end); the dumps
/// are never changed. The same directory twice is the A/A check. The phone
/// replays through `integration_test/library_paired_bench_test.dart`.
///
/// Output: one `PAIR id before_ms after_ms ratio=M ci=lo..hi [COLD ...]
/// pairs=N VERDICT` line per statement (M: the mean of the median of the pairs
/// that ran before first and of those that ran after first), then a summary
/// (worst ten, failures, the median ratio of the control statements, SQLite
/// version of the replaying process, wall time). Plans are printed when they
/// differ. The test fails when a statement is over its limit (`limitFor`),
/// differs in rows or digest, exists on one side only, leaves different table
/// states after a write chain, the dumps are not the same library, or nothing
/// can be decided.
///
/// Verdict: the interval of the median (the 2nd..8th of 9 sorted pairs, 4th..
/// 12th of 15, 16th..30th of 45; about 96 %). OK when its upper end is within
/// the limit, OVER when its lower end is above it, otherwise the statement is
/// measured again once with 3x the pairs; still undecided it is UNSURE and the
/// test fails with "not decided" (rerun with `BENCH_ONLY` on a quiet machine).
/// A statement under 2 ms is judged by +0.2 ms on the paired differences.
/// Cold pairs (a new connection, empty page cache) follow the same rule.
/// Controls whose median ratio is outside 0.97-1.03 also fail as "not
/// decided": one side was favoured for another reason than the change.
///
/// Write chains time SQL only: the statements are replayed in one transaction
/// that is rolled back, so Dart-side work (key and id generation) and the
/// commit the real code makes every batch are not in the time.
/// `write.playlistAddRemote` has no limit. For `write.savedQueueLocal`,
/// `write.savedQueueRemote`, `write.playlistAddLocal`, `write.scanInsert` and
/// `write.scanReread` the limit is for the whole write as the user feels it:
/// the dump holds `share`, SQL time over whole-step time, measured in
/// alternating runs on fresh copies (a ratio, so the clock speed of the dump
/// is not in it; the before dump's share is used, and a debug build's Dart
/// code is slower than release, which makes the growth look smaller). The
/// judged growth is (paired SQL ratio - 1) * share; the line prints all three.
/// Without `BENCH_DUMP` or both replay directories the tests are skipped (CI).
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
      final dump = await writePairedDump(
        dir,
        config.bench.shapes.single,
        scanFiles: config.scanFiles,
        commit: config.commit,
      );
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
