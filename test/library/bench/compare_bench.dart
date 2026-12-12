// Compares the `BENCH` / `PLAN` lines of rounds run before and after a
// change: the quick look, and the scan / write totals (Dart code included).
// Separate runs cannot resolve the +10 % limit on a laptop whose clock moves
// 2-3x between runs: the verdict comes from the paired replay
// (`paired_bench_test.dart`: both commits in one process, alternating).
// Plain Dart, so it runs without Flutter:
//
//   dart test/library/bench/compare_bench.dart \
//     --before a.log,b.log,c.log --after d.log,e.log,f.log \
//     [--before-shape S0-105k --after-shape S1] [--md out.md] \
//     --expect read,write,scan [--allow-few-rounds] \
//     [--before-extra x.log] [--after-extra y.log]
//
// One log is one round (a Linux run, or the phone's run.log; the lines may
// carry a prefix). Per statement and clock each side's value is the LOWEST of
// its rounds' medians, warm and cold alike: interference on a shared machine
// only adds time, so the best round is the closest to the cost of the query
// and a whole-run drift of one round does not count. Worst warm ratio first.
// NOISY: the second lowest round of a side is more than the statement's limit
// above its lowest (more than 0.2 ms under 2 ms), i.e. the best two rounds
// disagree, so a lucky single round never decides; rerun it. With one round
// per side this is not computable (`1 round`). The spread column (all rounds)
// is information only.
//
// A log is evidence only when it does not report "Some tests failed.", every
// part ended (`BENCH end` line), reported no problems and holds the records
// the end line counts. `--expect` is required: the parts every log must hold
// (a part that crashes in all logs would otherwise never be missed); their
// `only=` lists must agree. `--before` and `--after` need the same number of
// logs. Otherwise exit 2 naming the file. At least 3
// rounds per side, and a statement must have the same number of rounds on both
// sides (the lowest round can only get lower with more rounds): a rerun of
// some statements is a before / after pair given as `--before-extra` /
// `--after-extra`, which add rounds to the statements they hold.
//
// Control statements read no `tracks` column (`control.*` in the read part;
// the write and scan parts time a fixed table-free workload before and after
// their work, `write.control.*`, `scan.control.*`); their best-round ratio is
// the machine's drift between the sides, computed per part. A part without
// controls is NOISY. When the median of those
// ratios is outside 0.97-1.03 (warm or cold) the whole comparison is NOISY
// (exit 3): rerun, do not believe a pass or a fail. The median is printed in
// the header. Between two shapes only the controls that do not depend on the
// local row count are used, and the folder statements are only shown.
//
// Judged by the CPU time of the thread that ran the query (`warm_cpu_ms`,
// `cold_cpu_ms`) when every round on both sides has it, else by wall time; the
// `clock` column says which. Wall time on a shared machine includes waiting for
// a CPU, which is not the query's cost. CPU time leaves out disk waits too:
// here the data sits in the OS page cache, so on a quiet machine wall is about
// CPU, but a WAL fsync of a write path is not in it (wall is still shown).
//
// Limits, warm and cold alike: reads and other writes +10 %; scan insert /
// re-read +5 %; source hide / unhide and duplicate hiding +25 %; saved queue
// +10 %; a user-playlist add of remote songs and the controls are only shown.
// A baseline under 2 ms is judged by +0.2 ms. A write path whose CPU time
// passes but whose wall time is over the limit (disk waits are not in CPU
// time) is NOISY too.
// Exit: 2 bad input, 1 a failure, 3 only NOISY rows or controls that moved,
// 0 clean.
import 'dart:io';

import 'bench_compare.dart';
import 'bench_log.dart';

const _valueFlags = {
  '--before',
  '--after',
  '--before-extra',
  '--after-extra',
  '--before-shape',
  '--after-shape',
  '--md',
  '--expect',
};
const _boolFlags = {'--allow-few-rounds'};

String _ms(double? v) => v == null ? '-' : v.toStringAsFixed(3);

/// The markdown report of [rows].
String renderMarkdown(
  List<Row> rows, {
  required int beforeRounds,
  required int afterRounds,
  required bool sameShape,
  Map<String, Drift>? drift,
}) {
  final out = StringBuffer()
    ..writeln(
      'Rounds: $beforeRounds before, $afterRounds after. Judged by '
      '${rows.where((r) => !r.failed || r.beforeWarm != null).where((r) => r.clock == 'cpu').length} '
      'cpu, ${rows.where((r) => r.beforeWarm != null && r.clock == 'wall').length} wall.',
    )
    ..writeln(
      drift == null || drift.isEmpty
          ? 'Controls: none.'
          : [
              for (final e in drift.entries)
                e.value.count == 0
                    ? 'Controls ${e.key}: NONE - comparison is NOISY'
                    : 'Controls ${e.key} (${e.value.count}): median ratio '
                          'warm ${e.value.warm?.toStringAsFixed(3)}, cold '
                          '${e.value.cold?.toStringAsFixed(3)}'
                          '${controlsMoved({e.key: e.value}) ? ' - MOVED, comparison is NOISY' : ''}',
            ].join('\n'),
    )
    ..writeln()
    ..writeln(
      '| statement | before ms | after ms | ratio | clock | wall b / a | '
      'cpu b / a | spread % b / a | '
      '${sameShape ? 'rows+digest' : 'rows b / a'} | plan | cold before | '
      'cold after | verdict |',
    )
    ..writeln('|---|---:|---:|---:|---|---|---|---|---|---|---:|---:|---|');
  for (final r in rows) {
    final verdict = r.failed
        ? 'FAIL ${r.failures.join(', ')}'
        : r.noisy
        ? 'NOISY'
        : r.oneRound && !r.info
        ? 'ok (1 round)'
        : r.info
        ? 'info'
        : r.check
        ? 'check'
        : 'ok';
    if (r.beforeWarm == null || r.afterWarm == null) {
      out.writeln('| ${r.key} | | | | | | | | | | | | $verdict |');
      continue;
    }
    final rowsCell = sameShape
        ? (r.sameRows == true ? 'same' : 'DIFFERENT')
        : '${r.rowsBefore} / ${r.rowsAfter}';
    out.writeln(
      '| ${r.key} | ${_ms(r.beforeWarm)} | ${_ms(r.afterWarm)} | '
      'x${r.ratio.toStringAsFixed(2)} | ${r.clock} | '
      '${_ms(r.wallBefore)} / ${_ms(r.wallAfter)} | '
      '${_ms(r.cpuBefore)} / ${_ms(r.cpuAfter)} | '
      '${r.spreadBefore.toStringAsFixed(0)} / '
      '${r.spreadAfter.toStringAsFixed(0)} | $rowsCell | '
      '${r.planChanged ? 'changed' : 'same'} | ${_ms(r.beforeCold)} | '
      '${_ms(r.afterCold)} | $verdict |',
    );
  }
  out
    ..writeln()
    ..writeln(
      '${rows.length} statements, ${rows.where((r) => r.failed).length} '
      'failed, ${rows.where((r) => !r.failed && r.noisy).length} noisy, '
      '${rows.where((r) => r.check).length} to check, '
      '${rows.where((r) => r.planChanged).length} with a changed plan.',
    );
  return out.toString();
}

/// Problems that make the logs unusable as evidence; empty when fine.
List<String> validate(
  List<ParsedLog> main,
  List<ParsedLog> extra, {
  required Set<String>? expect,
}) {
  final out = <String>[];
  for (final log in [...main, ...extra]) {
    for (final p in checkLog(log)) {
      out.add('${log.path}: $p');
    }
  }
  if (main.isEmpty) return out;
  final parts = expect ?? main.first.parts;
  final only = main.first.only;
  for (final log in main) {
    if (log.parts.length != parts.length || !log.parts.containsAll(parts)) {
      out.add(
        '${log.path}: parts ${log.parts.toList()..sort()}, '
        'expected ${parts.toList()..sort()}',
      );
    }
    if (log.only.length != only.length || !log.only.containsAll(only)) {
      out.add(
        '${log.path}: only=${log.only.toList()..sort()} differs from '
        '${main.first.path}',
      );
    }
  }
  return out;
}

/// Runs the comparison; [read] gives a file's text. Returns the exit code and
/// the text to print.
({int code, String out}) run(
  List<String> args, {
  String Function(String path) read = _readFile,
}) {
  final opts = <String, String>{};
  final flags = <String>{};
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (_boolFlags.contains(a)) {
      flags.add(a);
    } else if (_valueFlags.contains(a) && i + 1 < args.length) {
      opts[a] = args[++i];
    } else {
      return (code: 2, out: 'unknown or incomplete argument: $a\n');
    }
  }
  List<String> files(String name) =>
      (opts[name] ?? '').split(',').where((s) => s.isNotEmpty).toList();
  final beforeFiles = files('--before');
  final afterFiles = files('--after');
  if (beforeFiles.isEmpty || afterFiles.isEmpty) {
    return (
      code: 2,
      out:
          'usage: dart compare_bench.dart --before a.log,b.log,c.log '
          '--after d.log,e.log,f.log [--before-shape S] [--after-shape S] '
          '[--md out.md] [--expect read,write,scan] [--allow-few-rounds] '
          '[--before-extra x.log] [--after-extra y.log]\n',
    );
  }
  ParsedLog load(String path) => parseLog(read(path), path: path);
  final bm = [for (final f in beforeFiles) load(f)];
  final am = [for (final f in afterFiles) load(f)];
  final be = [for (final f in files('--before-extra')) load(f)];
  final ae = [for (final f in files('--after-extra')) load(f)];
  final expectOpt = opts['--expect'];
  if (expectOpt == null) {
    return (
      code: 2,
      out: '--expect is required (e.g. --expect read,write,scan)\n',
    );
  }
  final expect = expectOpt.split(',').toSet();
  if (bm.length != am.length) {
    return (
      code: 2,
      out:
          '--before has ${bm.length} logs, --after ${am.length}: the lowest of '
          'more rounds is favoured, give the same number\n',
    );
  }
  final problems = [
    if (!flags.contains('--allow-few-rounds'))
      for (final (name, n) in [('before', bm.length), ('after', am.length)])
        if (n < 3) '$name has $n rounds, need 3 (--allow-few-rounds)',
    ...validate([...bm, ...am], [...be, ...ae], expect: expect),
  ];
  if (problems.isNotEmpty) {
    return (code: 2, out: '${problems.join('\n')}\n');
  }
  final bs = opts['--before-shape'];
  final as = opts['--after-shape'];
  final sameShape = bs == as;
  final beforeSide = Side(bm, be, bs);
  final afterSide = Side(am, ae, as);
  // A round missing from a main log is a failure of that statement; extra
  // rounds must come in pairs.
  final unequal = [
    for (final k in beforeSide.keys.intersection(afterSide.keys))
      if (beforeSide.extraCount(k) != afterSide.extraCount(k))
        '$k: ${beforeSide.extraCount(k)} extra rounds before, '
            '${afterSide.extraCount(k)} after',
  ];
  if (unequal.isNotEmpty) {
    return (
      code: 2,
      out:
          'a statement needs the same rounds on both sides:\n'
          '${unequal.take(10).join('\n')}\n',
    );
  }
  final rows = compare(beforeSide, afterSide, sameShape: sameShape);
  final drift = controlDrift(rows, sameShape: sameShape, parts: expect);
  final md = renderMarkdown(
    rows,
    beforeRounds: bm.length + be.length,
    afterRounds: am.length + ae.length,
    sameShape: sameShape,
    drift: drift,
  );
  final mdPath = opts['--md'];
  if (mdPath != null) File(mdPath).writeAsStringSync(md);
  final code = rows.isEmpty || rows.any((r) => r.failed)
      ? 1
      : rows.any((r) => r.noisy) || controlsMoved(drift)
      ? 3
      : 0;
  return (code: code, out: md);
}

String _readFile(String path) => File(path).readAsStringSync();

void main(List<String> args) {
  final result = run(args);
  stdout.write(result.out);
  exit(result.code);
}
