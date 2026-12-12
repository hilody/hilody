import 'dart:io';

import 'package:sqlite3/sqlite3.dart' as raw;

import 'bench_output.dart';
import 'paired_config.dart';
import 'paired_format.dart';
import 'paired_replay.dart';
import 'paired_report.dart';

/// Replays the dumps of [config] against each other and prints one `PAIR`
/// line per statement and a summary. Returns the failures (a statement over
/// its limit or not decided, a statement, result or end state that differs,
/// controls that moved, dumps that do not match); empty when the change is
/// within its limits.
Future<List<String>> runPairedReplay(
  PairedConfig config,
  BenchOutput out,
) async {
  final started = Stopwatch()..start();
  final scratch = await Directory.systemTemp.createTemp('hilody-bench-pair-');
  PairedSide? before, after;
  try {
    before = PairedSide.open('before', config.beforeDir!, scratch);
    after = PairedSide.open('after', config.afterDir!, scratch);
    return await _replay(before, after, config, out, started);
  } finally {
    before?.close();
    after?.close();
    await scratch.delete(recursive: true);
  }
}

String _label(PairedDump d) =>
    '${d.commit == null ? '' : '${d.commit} '}${d.shape} sqlite=${d.sqlite} '
    'schema=${d.schemaHash}';

Future<List<String>> _replay(
  PairedSide before,
  PairedSide after,
  PairedConfig config,
  BenchOutput out,
  Stopwatch started,
) async {
  final only = config.bench;
  final pairs = evenPairs(config.pairs);
  final sameShape = before.dump.shape == after.dump.shape;
  final failures = <String>[];
  final reports = <StatementReport>[];
  final sameSchema = before.dump.schemaHash == after.dump.schemaHash;
  await out.line(
    'PAIR start pairs=$pairs replay_sqlite=${raw.sqlite3.version.libVersion}',
  );
  await out.line('PAIR before ${_label(before.dump)} ${before.dump.counts}');
  await out.line(
    'PAIR after ${_label(after.dump)} ${after.dump.counts}'
    '${sameSchema ? ' (same schema: A/A)' : ''}',
  );
  if (sameShape && !_sameCounts(before.dump.counts, after.dump.counts)) {
    failures.add(
      'dumps differ in size: ${before.dump.counts} vs ${after.dump.counts}',
    );
  }
  Future<void> add(StatementReport r) async {
    reports.add(r);
    await out.line(r.line());
  }

  // Reads.
  final readsB = {for (final r in before.dump.reads) r.id: r.statement};
  final readsA = {for (final r in after.dump.reads) r.id: r.statement};
  failures.addAll(idMismatches(readsB.keys.toSet(), readsA.keys.toSet()));
  for (final id in readsB.keys) {
    final sb = readsB[id]!, sa = readsA[id];
    if (sa == null || !only.selectsStatement(id)) continue;
    // Same rows and digest when both sides are the same library; two shapes
    // (folder reads see different local rows) are only timed.
    final bad = sameShape
        ? resultMismatch(resultOf(before.warm, sb), resultOf(after.warm, sa))
        : null;
    final folder =
        !sameShape && (id.contains('.folder.') || id == 'folderRows.local');
    final r = await decide(
      id,
      (p) => measureRead(before, after, sb, sa, pairs: p),
      pairs: pairs,
      noLimit: folder,
    );
    if (bad != null) r.failures.add(bad);
    await add(r);
    await _planLine(before, after, id, sb, sa, r, out);
  }

  // Write chains: matched by the ids of their timed steps.
  final chainsA = {for (final c in after.dump.chains) _chainKey(c): c};
  final chainsB = {for (final c in before.dump.chains) _chainKey(c): c};
  failures.addAll(idMismatches(chainsB.keys.toSet(), chainsA.keys.toSet()));
  for (final key in chainsB.keys) {
    final cb = chainsB[key]!, ca = chainsA[key];
    if (ca == null) continue;
    final ids = [
      for (final s in cb)
        if (s.timed && only.selectsStatement(s.id)) s.id,
    ];
    if (ids.isEmpty) continue;
    final runs = <int, ChainMeasure>{};
    Future<Measure> measure(String id, int p) async =>
        (runs[p] ??= await measureChain(
          before,
          after,
          cb,
          ca,
          pairs: p,
        )).steps[id]!;
    for (final id in ids) {
      final stepB = cb.firstWhere((s) => s.id == id);
      final stepA = ca.firstWhere((s) => s.id == id);
      await add(
        await decide(
          id,
          (p) => measure(id, p),
          pairs: pairs,
          // The share comes from the before dump (the laptop's, on the phone).
          sqlShare: stepB.sqlShare,
          statements: stepA.statements.length,
        ),
      );
    }
    for (final run in runs.values) {
      for (final p in run.problems) {
        if (!failures.contains(p)) failures.add(p);
      }
    }
  }

  if (reports.isEmpty) failures.add('no statement was replayed');
  final all = failuresOf(reports, failures, sameShape: sameShape);
  for (final line in summary(
    reports,
    sqlite: 'replay_sqlite=${raw.sqlite3.version.libVersion}',
    wall: started.elapsed,
    extraFailures: failures,
    sameShape: sameShape,
  )) {
    await out.line(line);
  }
  return all;
}

/// Prints both plans when they differ, or when a statement under 2 ms got
/// much slower (a lost index hides under the +0.2 ms allowance).
Future<void> _planLine(
  PairedSide before,
  PairedSide after,
  String id,
  DumpStatement sb,
  DumpStatement sa,
  StatementReport r,
  BenchOutput out,
) async {
  final pb = rawPlan(before.warm, sb), pa = rawPlan(after.warm, sa);
  final slower = r.warmRatio > 1.5 && r.measure.warm.before.isNotEmpty;
  if (pb == pa && !slower) return;
  String cut(String s) => s.length > 380 ? '${s.substring(0, 380)}...' : s;
  await out.line(
    'PAIR plan $id ${pb == pa ? 'same' : 'changed'} before=${cut(pb)}',
  );
  if (pb != pa) await out.line('PAIR plan $id after=${cut(pa)}');
}

String _chainKey(List<DumpStep> chain) => [
  for (final s in chain)
    if (s.timed) s.id,
].join('+');

bool _sameCounts(Map<String, int> a, Map<String, int> b) =>
    a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
