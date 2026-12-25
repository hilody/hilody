import 'dart:io';

import 'package:hilody/src/database/database.dart';

import 'bench_case.dart';
import 'bench_config.dart';
import 'bench_db.dart';
import 'bench_output.dart';
import 'library_browse_cases.dart';
import 'library_control_cases.dart';
import 'library_scale_fixture.dart';
import 'library_song_cases.dart';
import 'query_capture.dart';
import 'thread_clock.dart';

/// Warm samples per statement (after one warm-up) and cold runs.
const int warmSamples = 5;
const int coldRuns = 3;
const int slowWarmSamples = 3;
const int _slowMicros = 1000000;

/// A fast statement is repeated until a sample lasts at least this long, and
/// the time of one execution is reported.
const Duration _minSample = Duration(milliseconds: 5);
const int _maxRepeat = 2048;

/// Under this a statement's own time is small enough for its preparation to
/// show in a sample.
const int _prepareMicros = 50000;

/// Median of three timed runs, in microseconds: the speed that decides how
/// often a sample repeats the statement.
Future<int> _probe(AppDatabase db, CapturedStatement s) async {
  final times = <int>[];
  for (var i = 0; i < 3; i++) {
    final watch = Stopwatch()..start();
    await _execute(db, s);
    times.add(watch.elapsedMicroseconds);
    if (times.last > _slowMicros) return times.last;
  }
  times.sort();
  return times[1];
}

/// Repeats per sample: a power of two, so a statement near the boundary does
/// not flip between two counts from round to round.
int _repeatFor(int oneMicros) {
  if (oneMicros <= 0) return _maxRepeat;
  if (oneMicros >= _minSample.inMicroseconds) return 1;
  var repeat = 1;
  while (repeat * oneMicros < _minSample.inMicroseconds &&
      repeat < _maxRepeat) {
    repeat *= 2;
  }
  return repeat;
}

/// A statement ready to time.
class _Planned {
  _Planned(this.id, this.statement);
  final String id;
  final CapturedStatement statement;
}

/// Read bench of every shape in [config]. Problems (a case with no statement
/// or no rows, an explicitly asked shape that cannot run) are collected per
/// shape, counted in the end line and returned, so one run lists all of them.
Future<List<String>> runReadBench(BenchConfig config, BenchOutput out) async {
  final problems = <String>[];
  for (final shape in config.shapes) {
    final dir = await Directory.systemTemp.createTemp('hilody-bench-');
    final bench = BenchDb(File('${dir.path}/hilody.db'));
    try {
      final shapeProblems = <String>[];
      final records = await _readShape(
        shape,
        bench,
        config,
        out,
        shapeProblems,
      );
      await out.publish(
        records,
        config: config,
        part: BenchPart.read,
        shape: shape.name,
        problems: shapeProblems.length,
      );
      problems.addAll(shapeProblems);
    } finally {
      await bench.close();
      await dir.delete(recursive: true);
    }
  }
  return problems;
}

Future<List<BenchRecord>> _readShape(
  LibraryShape shape,
  BenchDb bench,
  BenchConfig config,
  BenchOutput out,
  List<String> problems,
) async {
  final started = Stopwatch()..start();
  final capture = CaptureInterceptor();
  final seedDb = BenchDb(bench.file, interceptor: capture);
  final planned = <_Planned>[];
  try {
    await seedDb.open();
    final db = seedDb.db;
    if (shape.needsLibraryColumns &&
        !await tracksHaveColumns(db, ['in_library', 'excluded_at'])) {
      await out.line(
        'BENCH skip shape=${shape.name}: this schema has no in_library / '
        'excluded_at',
      );
      if (config.explicitShape) {
        problems.add('shape ${shape.name} needs in_library and excluded_at');
      }
      return const [];
    }
    final seeded = await seedLibraryScale(db, shape: shape);
    await out.line(
      'BENCH seeded shape=${shape.name} in ${started.elapsed.inSeconds}s',
    );
    final picks = await pickTargets(db, seeded, shape);
    final cases = [
      for (final c in [
        ...songListCases(db, picks),
        ...browseCases(db, picks),
        ...controlCases(db),
      ])
        if (config.selects(c.id)) c,
    ];
    for (final c in cases) {
      final got = await capture.capture(c.run);
      if (got.statements.isEmpty) {
        problems.add('${c.id}: no statement captured');
      }
      if (c.expectRows && got.result == 0) {
        problems.add('${c.id}: no rows (shape ${shape.name})');
      }
      if (c.timeCall) await out.line(await _callLine(c, shape.name));
      final many = got.statements.length > 1;
      for (var i = 0; i < got.statements.length; i++) {
        final id = many ? '${c.id}#${i + 1}' : c.id;
        if (config.selectsStatement(id)) {
          planned.add(_Planned(id, got.statements[i]));
        }
      }
    }
    if (config.only.isNotEmpty && planned.isEmpty) {
      problems.add('BENCH_ONLY selected no statement');
    }
  } finally {
    await seedDb.close();
  }
  final ids = <String>{};
  for (final p in planned) {
    if (!ids.add(p.id)) problems.add('${p.id}: id used twice');
  }
  await out.line(
    'BENCH captured ${planned.length} statements for shape=${shape.name}',
  );

  // Several cases send the same statement (a list and its list-and-sections
  // read, an artist page and the album read it is built from): time it once
  // and print the numbers under every id, the plan under the first.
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
  final records = <BenchRecord>[];
  for (final p in unique) {
    final w = warm[p]!;
    final ids = aliases[p]!;
    for (final id in ids) {
      records.add(
        BenchRecord(
          stmt: id,
          shape: shape.name,
          warmMs: w.ms,
          coldMs: cold[p]!.ms,
          warmCpuMs: w.cpuMs,
          coldCpuMs: cold[p]!.cpuMs,
          rows: w.result.rows,
          digest: w.result.digest,
          plan: id == ids.first ? plans[p]! : const [],
          aliasOf: id == ids.first ? null : ids.first,
        ),
      );
    }
  }
  await out.line(
    'BENCH done reads shape=${shape.name} in ${started.elapsed.inSeconds}s',
  );
  return records;
}

/// The warm times of a whole call; [BenchCase.run] ran once before.
Future<String> _callLine(BenchCase c, String shape) async {
  final ms = <double>[];
  for (var i = 0; i < warmSamples; i++) {
    final watch = Stopwatch()..start();
    await c.run();
    ms.add(watch.elapsedMicroseconds / 1000);
  }
  ms.sort();
  return 'BENCH call=${c.id} shape=$shape '
      'median_ms=${ms[ms.length ~/ 2].toStringAsFixed(1)} '
      'max_ms=${ms.last.toStringAsFixed(1)}';
}

Future<void> _execute(AppDatabase db, CapturedStatement s) =>
    db.customSelect(s.sql, variables: variablesOf(s.args)).get();

/// How one statement is sampled: how often to repeat it per sample.
class _Probe {
  _Probe(this.result, this.repeat, this.slow, this.oneMicros);
  final StatementResult result;
  final int repeat;
  final bool slow;
  final int oneMicros;
  final samples = <Sample>[];
}

/// Warm medians of [statements]. One execution of each gives its rows and
/// digest and its speed (a warm-up too); then the samples are taken in
/// passes over all statements, not one statement after another, so a burst
/// of load from another process on this shared machine lands in one sample of
/// many statements and the median drops it.
Future<Map<_Planned, ({double ms, double? cpuMs, StatementResult result})>>
_warmAll(AppDatabase db, List<_Planned> statements) async {
  final probes = <_Planned, _Probe>{};
  for (final p in statements) {
    final result = await runStatement(db, p.statement);
    final one = await _probe(db, p.statement);
    probes[p] = _Probe(result, _repeatFor(one), one > _slowMicros, one);
  }
  // A statement over a second long gets fewer samples: its time is far above
  // the noise, and a full set would hold the machine for a minute each.
  for (var pass = 0; pass < warmSamples; pass++) {
    for (final p in statements) {
      final probe = probes[p]!;
      if (probe.slow && pass >= slowWarmSamples) continue;
      // A fast statement is run once untimed first, so a sample never pays
      // for preparing it (193 statements cycle through the statement cache).
      if (probe.oneMicros < _prepareMicros) await _execute(db, p.statement);
      probe.samples.add(
        await timed(() => _execute(db, p.statement), repeat: probe.repeat),
      );
    }
  }
  return {
    for (final p in statements)
      p: (
        ms: medianOf(probes[p]!.samples).ms,
        cpuMs: medianOf(probes[p]!.samples).cpuMs,
        result: probes[p]!.result,
      ),
  };
}

/// Cold medians: [coldRuns] passes over all statements, each execution the
/// first on a freshly opened connection.
Future<Map<_Planned, ({double ms, double? cpuMs})>> _coldAll(
  BenchDb bench,
  List<_Planned> statements,
) async {
  final samples = {for (final p in statements) p: <Sample>[]};
  for (var pass = 0; pass < coldRuns; pass++) {
    for (final p in statements) {
      await bench.reopen();
      samples[p]!.add(await timed(() => _execute(bench.db, p.statement)));
    }
  }
  return {for (final p in statements) p: medianOf(samples[p]!)};
}
