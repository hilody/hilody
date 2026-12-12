import 'dart:io';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:kanaru/src/database/database.dart';

import 'package:sqlite3/sqlite3.dart' as raw;

import 'bench_compare.dart' show median;
import 'paired_format.dart';
import 'paired_replay.dart' show runChain;
import 'paired_recorder.dart';
import 'thread_clock.dart';

/// One step of a write chain: the production call, on an open database.
typedef ChainStep = Future<void> Function(AppDatabase db);

/// A fresh copy of [main] in [scratch], opened with the app's setup.
Future<AppDatabase> openChainCopy(
  File main,
  Directory scratch, {
  QueryInterceptor? interceptor,
}) async {
  final copy = File('${scratch.path}/chain.db');
  for (final f in scratch.listSync()) {
    f.deleteSync();
  }
  main.copySync(copy.path);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final executor = NativeDatabase(copy, setup: configureConnection);
  final db = AppDatabase(
    interceptor == null ? executor : executor.interceptWith(interceptor),
  );
  await db.customSelect('SELECT 1').get();
  return db;
}

/// Runs a chain on a fresh copy and returns what each step sent.
Future<List<DumpStep>> recordChain(
  File main,
  Directory scratch,
  Map<String, ChainStep> steps,
) async {
  final recorder = StatementRecorder();
  final db = await openChainCopy(main, scratch, interceptor: recorder);
  try {
    final out = <DumpStep>[];
    for (final e in steps.entries) {
      final sink = <DumpStatement>[];
      recorder.sink = sink;
      await e.value(db);
      recorder.sink = null;
      out.add(DumpStep(e.key, sink));
    }
    return out;
  } finally {
    await db.close();
  }
}

/// Time of each `write.*` step of a chain, Dart code included, on a fresh
/// copy; setup steps untimed and nothing recording. CPU time of the thread,
/// or wall time where there is no such clock.
Future<Map<String, double>> timeWriteSteps(
  File main,
  Directory scratch,
  Map<String, ChainStep> steps,
) async {
  final db = await openChainCopy(main, scratch);
  try {
    final out = <String, double>{};
    for (final e in steps.entries) {
      if (e.key.startsWith('write.')) {
        final s = await timed(() => e.value(db));
        out[e.key] = s.cpuMs ?? s.ms;
      } else {
        await e.value(db);
      }
    }
    return out;
  } finally {
    await db.close();
  }
}

/// The SQL-only time of each timed step of [recorded] (the statements the
/// chain sent, replayed on a fresh copy in [scratch] in one transaction that
/// is rolled back).
Map<String, double> timeSqlSteps(
  File main,
  Directory scratch,
  List<DumpStep> recorded,
) {
  for (final f in scratch.listSync()) {
    f.deleteSync();
  }
  final copy = main.copySync('${scratch.path}/sql.db');
  final d = raw.sqlite3.open(copy.path);
  try {
    configureConnection(d);
    final times = runChain(d, recorded);
    return {
      for (var i = 0; i < recorded.length; i++)
        if (recorded[i].timed) recorded[i].id: times[i],
    };
  } finally {
    d.close();
  }
}

/// How much of each timed step is SQL: `SQL-only time / whole-step time`,
/// the median of [pairs] pairs run alternately, each on a fresh copy of
/// [main]. A ratio, so the speed of the clock at dump time is not in it.
Future<Map<String, double>> measureShares(
  File main,
  Directory wholeScratch,
  Directory sqlScratch,
  Map<String, ChainStep> steps,
  List<DumpStep> recorded, {
  int pairs = 10,
}) async {
  final shares = <String, List<double>>{};
  for (var i = 0; i < pairs; i++) {
    late Map<String, double> whole, sql;
    if (i.isEven) {
      whole = await timeWriteSteps(main, wholeScratch, steps);
      sql = timeSqlSteps(main, sqlScratch, recorded);
    } else {
      sql = timeSqlSteps(main, sqlScratch, recorded);
      whole = await timeWriteSteps(main, wholeScratch, steps);
    }
    for (final id in whole.keys) {
      shares
          .putIfAbsent(id, () => [])
          .add(math.min(1.0, sql[id]! / whole[id]!));
    }
  }
  return {for (final e in shares.entries) e.key: median(e.value)};
}
