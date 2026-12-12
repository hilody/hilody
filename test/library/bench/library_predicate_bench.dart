import 'dart:io';

import 'package:kanaru/src/database/database.dart';

import 'bench_case.dart';
import 'bench_config.dart';
import 'bench_db.dart';
import 'library_browse_cases.dart';
import 'library_scale_fixture.dart';
import 'library_song_cases.dart';
import 'query_capture.dart';

/// Warm samples per statement (after one warm-up) and cold runs.
const int warmSamples = 5;
const int coldRuns = 3;
const int slowWarmSamples = 3;
const int _slowMicros = 1000000;

/// A fast statement is repeated until a sample lasts at least this long, and
/// the time of one execution is reported.
const Duration _minSample = Duration(milliseconds: 5);
const int _maxRepeat = 2000;

/// A statement ready to time.
class _Planned {
  _Planned(this.id, this.statement);
  final String id;
  final CapturedStatement statement;
}

/// Read bench of every shape in [config]. Problems (a case with no statement
/// or no rows) are collected and returned, so one run lists all of them.
Future<List<String>> runReadBench(BenchConfig config, BenchOutput out) async {
  final problems = <String>[];
  for (final shape in config.shapes) {
    final dir = await Directory.systemTemp.createTemp('hilody-bench-');
    final bench = BenchDb(File('${dir.path}/hilody.db'));
    try {
      problems.addAll(await _readShape(shape, bench, dir, out));
    } finally {
      await bench.close();
      await dir.delete(recursive: true);
    }
  }
  return problems;
}

Future<List<String>> _readShape(
  LibraryShape shape,
  BenchDb bench,
  Directory dir,
  BenchOutput out,
) async {
  final started = Stopwatch()..start();
  final capture = CaptureInterceptor();
  final seedDb = BenchDb(bench.file, interceptor: capture);
  final planned = <_Planned>[];
  final problems = <String>[];
  try {
    await seedDb.open();
    final db = seedDb.db;
    if (shape.needsLibraryColumns &&
        !await tracksHaveColumns(db, ['in_library', 'excluded_at'])) {
      out.line(
        'BENCH skip shape=${shape.name}: this schema has no in_library / '
        'excluded_at',
      );
      return problems;
    }
    final seeded = await seedLibraryScale(db, shape: shape);
    out.line(
      'BENCH seeded shape=${shape.name} in ${started.elapsed.inSeconds}s',
    );
    final picks = await pickTargets(db, seeded, shape);
    final cases = [...songListCases(db, picks), ...browseCases(db, picks)];
    for (final c in cases) {
      final got = await capture.capture(c.run);
      if (got.statements.isEmpty) {
        problems.add('${c.id}: no statement captured');
      }
      if (c.expectRows && got.result == 0) {
        problems.add('${c.id}: no rows (shape ${shape.name})');
      }
      final many = got.statements.length > 1;
      for (var i = 0; i < got.statements.length; i++) {
        planned.add(
          _Planned(many ? '${c.id}#${i + 1}' : c.id, got.statements[i]),
        );
      }
    }
  } finally {
    await seedDb.close();
  }
  final ids = <String>{};
  for (final p in planned) {
    if (!ids.add(p.id)) problems.add('${p.id}: id used twice');
  }
  out.line(
    'BENCH captured ${planned.length} statements for shape=${shape.name}',
  );

  // Several cases send the same statement (a list and its list-and-sections
  // read, an artist page and the album read it is built from): time it once
  // and print the numbers under every id.
  final firstOf = <String, _Planned>{};
  final aliases = <_Planned, List<String>>{};
  for (final p in planned) {
    final first = firstOf.putIfAbsent(p.statement.key, () => p);
    aliases.putIfAbsent(first, () => []).add(p.id);
  }
  final unique = aliases.keys.toList();

  await bench.open();
  final warm = await _warmAll(bench.db, unique);
  final plans = <_Planned, List<String>>{};
  for (final p in unique) {
    plans[p] = await planOf(bench.db, p.statement);
  }
  final cold = await _coldAll(bench, unique);
  for (final p in unique) {
    final w = warm[p]!;
    for (final id in aliases[p]!) {
      out.add(
        BenchRecord(
          stmt: id,
          shape: shape.name,
          warmMs: w.ms,
          coldMs: cold[p],
          rows: w.result.rows,
          digest: w.result.digest,
          plan: plans[p]!,
        ),
      );
    }
  }
  out.line(
    'BENCH done reads shape=${shape.name} in ${started.elapsed.inSeconds}s',
  );
  return problems;
}

Future<void> _execute(AppDatabase db, CapturedStatement s) =>
    db.customSelect(s.sql, variables: variablesOf(s.args)).get();

/// How one statement is sampled: how often to repeat it per sample.
class _Probe {
  _Probe(this.result, this.repeat, this.slow);
  final StatementResult result;
  final int repeat;
  final bool slow;
  final samples = <double>[];
}

/// Warm medians of [statements]. One execution of each gives its rows and
/// digest and its speed (a warm-up too); then the samples are taken in
/// passes over all statements, not one statement after another, so a burst
/// of load from another process on this shared machine lands in one sample of
/// many statements and the median drops it.
Future<Map<_Planned, ({double ms, StatementResult result})>> _warmAll(
  AppDatabase db,
  List<_Planned> statements,
) async {
  final probes = <_Planned, _Probe>{};
  for (final p in statements) {
    final result = await runStatement(db, p.statement);
    final watch = Stopwatch()..start();
    await _execute(db, p.statement);
    final one = watch.elapsedMicroseconds;
    final repeat = one >= _minSample.inMicroseconds || one == 0
        ? 1
        : (_minSample.inMicroseconds / one).ceil().clamp(1, _maxRepeat);
    probes[p] = _Probe(result, repeat, one > _slowMicros);
  }
  // A statement over a second long gets fewer samples: its time is far above
  // the noise, and a full set would hold the machine for a minute each.
  for (var pass = 0; pass < warmSamples; pass++) {
    for (final p in statements) {
      final probe = probes[p]!;
      if (probe.slow && pass >= slowWarmSamples) continue;
      final watch = Stopwatch()..start();
      for (var r = 0; r < probe.repeat; r++) {
        await _execute(db, p.statement);
      }
      probe.samples.add(watch.elapsedMicroseconds / probe.repeat / 1000);
    }
  }
  return {
    for (final p in statements)
      p: (ms: median(probes[p]!.samples), result: probes[p]!.result),
  };
}

/// Cold medians: [coldRuns] passes over all statements, each execution the
/// first on a freshly opened connection.
Future<Map<_Planned, double>> _coldAll(
  BenchDb bench,
  List<_Planned> statements,
) async {
  final samples = {for (final p in statements) p: <double>[]};
  for (var pass = 0; pass < coldRuns; pass++) {
    for (final p in statements) {
      await bench.reopen();
      final watch = Stopwatch()..start();
      await _execute(bench.db, p.statement);
      samples[p]!.add(watch.elapsedMicroseconds / 1000);
    }
  }
  return {for (final p in statements) p: median(samples[p]!)};
}
