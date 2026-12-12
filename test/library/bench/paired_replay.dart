import 'dart:io';
import 'dart:math' as math;

import 'package:kanaru/src/database/database.dart' show configureConnection;
import 'package:sqlite3/sqlite3.dart' as raw;

import 'paired_format.dart';
import 'paired_report.dart';
import 'query_capture.dart';
import 'thread_clock.dart';

/// One dump opened for replay: its statements and a private copy of its
/// database file (a dump is never changed).
class PairedSide {
  PairedSide._(this.label, this.dump, this.path) : warm = _open(path);

  final String label;
  final PairedDump dump;
  final String path;

  /// The connection of the warm runs; its page cache stays full.
  final raw.Database warm;

  /// Reads [dir] and copies its database into [scratch]. A directory the
  /// process cannot read (the phone: files pushed with adb must be world
  /// readable) is an error naming the path.
  factory PairedSide.open(String label, String dir, Directory scratch) {
    String where(String name) => '$dir/$name';
    try {
      final dump = PairedDump.parse(
        File(where(PairedDump.fileName)).readAsStringSync(),
      );
      final copy = '${scratch.path}/$label.db';
      File(where(PairedDump.dbName)).copySync(copy);
      return PairedSide._(label, dump, copy);
    } on FileSystemException catch (e) {
      throw StateError(
        '$label dump: cannot read ${e.path ?? dir}: ${e.message}. The '
        'directory must hold ${PairedDump.dbName} and ${PairedDump.fileName} '
        'and be readable by the app (on the phone: adb push, then chmod 755 '
        'the directory and 644 the files).',
      );
    }
  }

  static raw.Database _open(String path) {
    final d = raw.sqlite3.open(path);
    configureConnection(d);
    return d;
  }

  /// A connection with an empty page cache, its schema read.
  raw.Database openCold() {
    final d = _open(path);
    d.select('PRAGMA schema_version');
    d.select('SELECT count(*) FROM sqlite_master');
    return d;
  }

  void close() => warm.close();
}

/// CPU time of the thread running [f], or wall time where the platform has
/// no thread clock.
double cpuMs(void Function() f) {
  final clock = ThreadClock.now();
  final watch = Stopwatch()..start();
  f();
  watch.stop();
  return ThreadClock.since(clock) ?? watch.elapsedMicroseconds / 1000;
}

void _drain(raw.Database d, DumpStatement s, raw.PreparedStatement? prepared) {
  final stmt = prepared ?? d.prepare(s.sql);
  final cursor = stmt.selectCursor(s.args);
  while (cursor.moveNext()) {
    cursor.current.values;
  }
  if (prepared == null) stmt.close();
}

/// Row count and digest of one execution, for the correctness check.
StatementResult resultOf(raw.Database d, DumpStatement s) =>
    summarise(d.select(s.sql, s.args), hasOuterOrderBy(s.sql));

/// Paired warm and cold times of one read. Each pair runs the before and the
/// after statement next to each other, the order flipped every pair, so a
/// drift of the machine hits both sides.
Measure measureRead(
  PairedSide before,
  PairedSide after,
  DumpStatement sb,
  DumpStatement sa, {
  required int pairs,
}) {
  final pb = before.warm.prepare(sb.sql);
  final pa = after.warm.prepare(sa.sql);
  try {
    _drain(before.warm, sb, pb);
    _drain(after.warm, sa, pa);
    final one = cpuMs(() => _drain(before.warm, sb, pb));
    // Fast statements run several times per sample so a sample is >= 4 ms.
    final reps = one >= 4 ? 1 : (4 / math.max(one, 0.01)).ceil().clamp(1, 400);
    final warmPairs = one > 300 ? math.max(5, pairs ~/ 3) : pairs;
    double warm(PairedSide s, DumpStatement st, raw.PreparedStatement p) =>
        cpuMs(() {
          for (var i = 0; i < reps; i++) {
            _drain(s.warm, st, p);
          }
        }) /
        reps;
    double cold(PairedSide s, DumpStatement st) {
      final d = s.openCold();
      try {
        return cpuMs(() => _drain(d, st, null));
      } finally {
        d.close();
      }
    }

    final w = _pairs(
      warmPairs,
      () => warm(before, sb, pb),
      () => warm(after, sa, pa),
    );
    final c = _pairs(
      math.max(9, warmPairs),
      () => cold(before, sb),
      () => cold(after, sa),
    );
    return Measure(w, cold: c);
  } finally {
    pb.close();
    pa.close();
  }
}

PairedSamples _pairs(int n, double Function() b, double Function() a) {
  final xs = <double>[], ys = <double>[];
  for (var i = 0; i < n; i++) {
    if (i.isEven) {
      xs.add(b());
      ys.add(a());
    } else {
      ys.add(a());
      xs.add(b());
    }
  }
  return PairedSamples(xs, ys);
}

/// Runs the statements of [chain] in one transaction that is rolled back,
/// and returns the SQL time of each step (setup steps run, untimed). Dart
/// work between statements is not in it.
List<double> runChain(raw.Database d, List<DumpStep> chain) {
  final cache = <String, raw.PreparedStatement>{};
  d.execute('BEGIN');
  try {
    return [
      for (final step in chain)
        step.timed
            ? cpuMs(() => _runStep(d, step, cache))
            : () {
                _runStep(d, step, cache);
                return 0.0;
              }(),
    ];
  } finally {
    for (final s in cache.values) {
      s.close();
    }
    d.execute('ROLLBACK');
  }
}

void _runStep(
  raw.Database d,
  DumpStep step,
  Map<String, raw.PreparedStatement> cache,
) {
  for (final s in step.statements) {
    final st = cache[s.sql] ??= d.prepare(s.sql);
    if (s.returnsRows) {
      st.select(s.args);
    } else {
      st.execute(s.args);
    }
  }
}

/// Paired SQL times of every timed step of a chain: one warm-up pair, then
/// [pairs] pairs (fewer when the chain is slow), writes rolled back.
Map<String, Measure> measureChain(
  PairedSide before,
  PairedSide after,
  List<DumpStep> cb,
  List<DumpStep> ca, {
  required int pairs,
}) {
  final timed = [
    for (var k = 0; k < cb.length; k++)
      if (cb[k].timed) k,
  ];
  final xs = {for (final k in timed) k: <double>[]};
  final ys = {for (final k in timed) k: <double>[]};
  var n = pairs;
  for (var i = -1; i < n; i++) {
    final watch = Stopwatch()..start();
    late List<double> b, a;
    if (i.isEven) {
      b = runChain(before.warm, cb);
      a = runChain(after.warm, ca);
    } else {
      a = runChain(after.warm, ca);
      b = runChain(before.warm, cb);
    }
    if (i < 0) {
      // Slow chains (seconds per run) get fewer pairs.
      if (watch.elapsedMilliseconds > 6000) n = math.max(5, pairs ~/ 3);
      continue;
    }
    for (final k in timed) {
      xs[k]!.add(b[k]);
      ys[k]!.add(a[k]);
    }
  }
  return {
    for (final k in timed) cb[k].id: Measure(PairedSamples(xs[k]!, ys[k]!)),
  };
}
