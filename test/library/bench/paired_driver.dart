import 'dart:io';

import 'bench_output.dart';
import 'paired_config.dart';
import 'paired_format.dart';
import 'paired_replay.dart';
import 'paired_report.dart';

/// Replays the dumps of [config] against each other and prints one `PAIR`
/// line per statement and a summary. Returns the failures (a statement over
/// its limit, a statement or result that differs, a dump that does not
/// match); empty when the change is within its limits.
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

Future<List<String>> _replay(
  PairedSide before,
  PairedSide after,
  PairedConfig config,
  BenchOutput out,
  Stopwatch started,
) async {
  final only = config.bench;
  final sameShape = before.dump.shape == after.dump.shape;
  final failures = <String>[];
  final reports = <StatementReport>[];
  await out.line(
    'PAIR start before=${before.dump.shape} after=${after.dump.shape} '
    'pairs=${config.pairs} sqlite=${before.dump.sqlite} '
    '${before.dump.counts}',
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
    final bad = sameShape
        ? resultMismatch(resultOf(before.warm, sb), resultOf(after.warm, sa))
        : null;
    // Two shapes: the folder reads see different local rows, so only shown.
    final folder =
        !sameShape && (id.contains('.folder.') || id == 'folderRows.local');
    final r = await decide(
      id,
      (p) async => measureRead(before, after, sb, sa, pairs: p),
      pairs: config.pairs,
      noLimit: folder,
    );
    if (bad != null) r.failures.add(bad);
    await add(r);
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
    final runs = <int, Map<String, Measure>>{};
    Measure measure(String id, int pairs) => (runs[pairs] ??= measureChain(
      before,
      after,
      cb,
      ca,
      pairs: pairs,
    ))[id]!;
    for (final id in ids) {
      final stepB = cb.firstWhere((s) => s.id == id);
      final stepA = ca.firstWhere((s) => s.id == id);
      await add(
        await decide(
          id,
          (p) async => measure(id, p),
          pairs: config.pairs,
          dartMs: stepB.dartMs,
          statements: stepA.statements.length,
        ),
      );
    }
  }

  if (reports.isEmpty) failures.add('no statement was replayed');
  for (final line in summary(
    reports,
    sqlite: before.dump.sqlite,
    wall: started.elapsed,
    extraFailures: failures,
    sameShape: sameShape,
  )) {
    await out.line(line);
  }
  return failuresOf(reports, failures);
}

String _chainKey(List<DumpStep> chain) => [
  for (final s in chain)
    if (s.timed) s.id,
].join('+');

bool _sameCounts(Map<String, int> a, Map<String, int> b) =>
    a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
