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

/// Lets the event loop run (the phone's UI thread, log lines) between pairs;
/// never inside a timed region.
Future<void> _yield() async {
  await Future<void>.delayed(Duration.zero);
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

/// `EXPLAIN QUERY PLAN` of [s], rows joined with ` | `.
String rawPlan(raw.Database d, DumpStatement s) => [
  for (final r in d.select('EXPLAIN QUERY PLAN ${s.sql}', s.args)) r['detail'],
].join(' | ');

/// Pair counts are even (both orders equally often) and at least 10 (an
/// interval of the median needs 9): [n] made so.
int evenPairs(int n) {
  final m = math.max(n, 10);
  return m.isOdd ? m + 1 : m;
}

/// Paired warm and cold times of one read. Each pair runs the before and the
/// after statement next to each other, the order flipped every pair, so a
/// drift of the machine hits both sides.
Future<Measure> measureRead(
  PairedSide before,
  PairedSide after,
  DumpStatement sb,
  DumpStatement sa, {
  required int pairs,
}) async {
  final pb = before.warm.prepare(sb.sql);
  final pa = after.warm.prepare(sa.sql);
  try {
    _drain(before.warm, sb, pb);
    _drain(after.warm, sa, pa);
    final one = cpuMs(() => _drain(before.warm, sb, pb));
    // Fast statements run several times per sample so a sample is >= 4 ms.
    final reps = one >= 4 ? 1 : (4 / math.max(one, 0.01)).ceil().clamp(1, 400);
    final warmPairs = evenPairs(one > 300 ? pairs ~/ 3 : pairs);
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

    final w = await _pairs(
      warmPairs,
      () => warm(before, sb, pb),
      () => warm(after, sa, pa),
    );
    final c = await _pairs(
      evenPairs(warmPairs),
      () => cold(before, sb),
      () => cold(after, sa),
    );
    return Measure(w, cold: c);
  } finally {
    pb.close();
    pa.close();
  }
}

Future<PairedSamples> _pairs(
  int n,
  double Function() b,
  double Function() a,
) async {
  final xs = <double>[], ys = <double>[];
  for (var i = 0; i < n; i++) {
    if (i.isEven) {
      xs.add(b());
      ys.add(a());
    } else {
      ys.add(a());
      xs.add(b());
    }
    await _yield();
  }
  return PairedSamples(xs, ys);
}

/// Runs the statements of [chain] in one transaction that is rolled back,
/// and returns the SQL time of each step (setup steps run, untimed).
/// [beforeRollback] runs after the last step. Dart work between statements,
/// and the commit the real code makes, are not in the time.
List<double> runChain(
  raw.Database d,
  List<DumpStep> chain, {
  void Function()? beforeRollback,
}) {
  final cache = <String, raw.PreparedStatement>{};
  d.execute('BEGIN');
  try {
    final times = <double>[];
    for (final step in chain) {
      if (step.timed) {
        times.add(cpuMs(() => _runStep(d, step, cache)));
      } else {
        _runStep(d, step, cache);
        times.add(0);
      }
    }
    beforeRollback?.call();
    return times;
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

/// Row count and rowid sum of every table, by name.
Map<String, String> tableState(raw.Database d) {
  final names = [
    for (final r in d.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%' ORDER BY name",
    ))
      r['name'] as String,
  ];
  String of(String t) {
    try {
      final r = d
          .select(
            'SELECT count(*) AS n, coalesce(sum(rowid), 0) AS s FROM "$t"',
          )
          .first;
      return '${r['n']}/${r['s']}';
    } on raw.SqliteException {
      return 'n/a';
    }
  }

  return {for (final t in names) t: of(t)};
}

/// What a chain measured: paired times of each timed step, and the tables
/// whose state differed after the chain on the two sides.
typedef ChainMeasure = ({Map<String, Measure> steps, List<String> problems});

/// Paired SQL times of every timed step of a chain: one warm-up pair, then
/// [pairs] pairs (fewer when the chain is slow), writes rolled back. The
/// warm-up pair also compares the state both sides ended in.
Future<ChainMeasure> measureChain(
  PairedSide before,
  PairedSide after,
  List<DumpStep> cb,
  List<DumpStep> ca, {
  required int pairs,
}) async {
  final timed = [
    for (var k = 0; k < cb.length; k++)
      if (cb[k].timed) k,
  ];
  final xs = {for (final k in timed) k: <double>[]};
  final ys = {for (final k in timed) k: <double>[]};
  final problems = <String>[];
  var n = pairs;
  Map<String, String>? stateB, stateA;
  for (var i = -1; i < n; i++) {
    final watch = Stopwatch()..start();
    late List<double> b, a;
    void keep(bool first, raw.Database d, List<DumpStep> c) {
      void snap() => first ? stateB = tableState(d) : stateA = tableState(d);
      final t = runChain(d, c, beforeRollback: i < 0 ? snap : null);
      first ? b = t : a = t;
    }

    if (i.isEven) {
      keep(true, before.warm, cb);
      keep(false, after.warm, ca);
    } else {
      keep(false, after.warm, ca);
      keep(true, before.warm, cb);
    }
    if (i < 0) {
      // Slow chains (seconds per run) get fewer pairs.
      if (watch.elapsedMilliseconds > 6000) n = evenPairs(pairs ~/ 3);
      for (final t in stateB!.keys) {
        if (stateA![t] != null && stateA![t] != stateB![t]) {
          problems.add(
            '${cb.first.id}: table $t ends as ${stateB![t]} vs ${stateA![t]}',
          );
        }
      }
      continue;
    }
    for (final k in timed) {
      xs[k]!.add(b[k]);
      ys[k]!.add(a[k]);
    }
    await _yield();
  }
  return (
    steps: {
      for (final k in timed) cb[k].id: Measure(PairedSamples(xs[k]!, ys[k]!)),
    },
    problems: problems,
  );
}

/// Drain a captured statement with the same cursor as paired reads.
void drainRead(raw.Database db, DumpStatement statement) =>
    _drain(db, statement, null);
