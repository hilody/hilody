import 'package:flutter_test/flutter_test.dart';

import 'bench_compare.dart';
import 'bench_log.dart';
import 'bench_config.dart';
import 'compare_bench.dart';
import 'thread_clock.dart';

/// The control statements of one part, steady.
Map<String, double> _controlsOf(String part) => switch (part) {
  'read' => {'control.c': 5.0},
  'write' => {'write.control.before': 5.0, 'write.control.after': 5.0},
  _ => {'scan.control.before': 5.0, 'scan.control.after': 5.0},
};

/// A whole log: a `BENCH` line per statement, then an end line per part.
String logOf(
  Map<String, double> warm, {
  Map<String, double>? cold,
  String shape = 'S0',
  String digest = 'aa',
  int rows = 100,
  int problems = 0,
  String only = '',
  bool end = true,
  String prefix = '',
  String extra = '',
  Map<String, double>? cpu,
  bool controls = true,
  Map<String, double> controlWarm = const {},
}) {
  final withControls = {
    ...warm,
    if (controls)
      for (final p in {for (final k in warm.keys) partOf(k)}) ..._controlsOf(p),
    ...controlWarm,
  };
  final lines = [
    for (final e in withControls.entries)
      '${prefix}BENCH stmt=${e.key} shape=$shape warm_ms=${e.value} '
          'cold_ms=${cold == null ? '-' : cold[e.key] ?? e.value}'
          '${cpu == null ? '' : ' warm_cpu_ms=${cpu[e.key] ?? e.value} cold_cpu_ms=${cpu[e.key] ?? e.value}'} '
          'rows=$rows digest=$digest',
  ];
  final parts = {for (final k in withControls.keys) partOf(k)};
  return [
    ...lines,
    if (extra.isNotEmpty) extra,
    if (end)
      for (final p in parts)
        'BENCH end part=$p shape=$shape '
            'records=${withControls.keys.where((k) => partOf(k) == p).length} '
            'problems=$problems${only.isEmpty ? '' : ' only=$only'}',
  ].join('\n');
}

({int code, String out}) compareFiles(
  List<String> before,
  List<String> after, {
  List<String> args = const [],
  Map<String, String> more = const {},
}) {
  final files = <String, String>{
    for (var i = 0; i < before.length; i++) 'b$i.log': before[i],
    for (var i = 0; i < after.length; i++) 'a$i.log': after[i],
    ...more,
  };
  return run([
    '--before',
    [for (var i = 0; i < before.length; i++) 'b$i.log'].join(','),
    '--after',
    [for (var i = 0; i < after.length; i++) 'a$i.log'].join(','),
    if (!args.contains('--expect')) ...[
      '--expect',
      parseLog(before.first).parts.join(','),
    ],
    ...args,
  ], read: (p) => files[p] ?? (throw StateError('no $p')));
}

const _stmts = {
  'songIds.a': 10.0,
  'genreSummaries': 20.0,
  'write.scanInsert': 100.0,
};

Map<String, double> scaled(double f, [Map<String, double> base = _stmts]) => {
  for (final e in base.entries) e.key: e.value * f,
};

List<String> rounds(
  Map<String, double> m, [
  List<double> f = const [1, 1.01, 0.99],
]) => [for (final x in f) logOf(scaled(x, m))];

void main() {
  group('parseLog', () {
    test('finds lines behind a prefix, joins plan parts, resolves aliases', () {
      final log = parseLog(
        [
          logOf(
            {'a': 1.5},
            cold: {'a': 3},
            prefix: 'I/flutter (123): ',
            controls: false,
          ),
          'I/flutter: PLAN stmt=a shape=S0 part=2/2 plan=world',
          'I/flutter: PLAN stmt=a shape=S0 part=1/2 plan=hello ',
          'PLAN stmt=b shape=S0 alias_of=a',
        ].join('\n'),
      );
      expect(log.lines.single.warmMs, 1.5);
      expect(log.lines.single.coldMs, 3);
      expect(log.plans['a@S0'], 'hello world');
      expect(log.plans['b@S0'], 'hello world');
      expect(log.ends.single.records, 1);
    });

    test('a write line has no cold time', () {
      final log = parseLog(
        'BENCH stmt=write.scanInsert shape=S0 kind=write warm_ms=10.000 '
        'cold_ms=- rows=5 digest=ff',
      );
      expect(log.lines.single.coldMs, isNull);
      expect(partOf('write.scanInsert'), 'scan');
      expect(partOf('write.dupHidingOn'), 'write');
      expect(partOf('songIds.a'), 'read');
    });

    test('checkLog names a cut, thinned or failed log', () {
      expect(checkLog(parseLog(logOf(_stmts))), isEmpty);
      expect(checkLog(parseLog('')), isNotEmpty);
      expect(checkLog(parseLog(logOf(_stmts, end: false))), isNotEmpty);
      expect(checkLog(parseLog(logOf(_stmts, problems: 2))), isNotEmpty);
      final thin = logOf(_stmts).split('\n')..removeAt(0);
      expect(checkLog(parseLog(thin.join('\n'))), isNotEmpty);
    });
  });

  group('limits', () {
    test('a read may grow 10 %, a scan 5 %, a hide 25 %', () {
      expect(limitFor('songIds.all')!.allows(100, 110), isTrue);
      expect(limitFor('songIds.all')!.allows(100, 111), isFalse);
      expect(limitFor('write.scanInsert')!.allows(1000, 1050), isTrue);
      expect(limitFor('write.scanInsert')!.allows(1000, 1060), isFalse);
      expect(limitFor('write.sourceHide')!.allows(100, 125), isTrue);
      expect(limitFor('write.dupHidingOn')!.allows(100, 126), isFalse);
      expect(limitFor('write.savedQueueLocal')!.allows(100, 111), isFalse);
      expect(limitFor('write.playlistAddRemote'), isNull);
    });

    test('under 2 ms the allowance is 0.2 ms, not a ratio', () {
      final l = limitFor('x')!;
      expect(l.allows(0.5, 0.7), isTrue);
      expect(l.allows(0.5, 0.71), isFalse);
      expect(l.allows(1.9, 2.1), isTrue);
      expect(l.allows(2.0, 2.3), isFalse);
    });

    test('noise: the two best rounds disagree', () {
      final l = limitFor('x')!;
      expect(l.noisy([100, 105, 300]), isFalse);
      expect(l.noisy([100, 112, 108]), isFalse);
      expect(l.noisy([100, 125, 126]), isTrue);
      expect(l.noisy([0.5, 0.6, 5]), isFalse);
      expect(l.noisy([0.5, 0.9, 0.95]), isTrue);
      expect(l.noisy([100]), isFalse);
    });
  });

  group('run: exit codes', () {
    test('a drifted round does not fail equal code', () {
      final r = compareFiles(
        rounds(_stmts, [1, 1.01, 1.4]),
        rounds(_stmts, [1.02, 1.5, 1.03]),
      );
      expect(r.code, 0, reason: r.out);
    });

    test('a real +15 % in every round fails', () {
      final r = compareFiles(
        rounds(_stmts, [1, 1.01, 1.02]),
        rounds(_stmts, [1.15, 1.16, 1.17]),
      );
      expect(r.code, 1, reason: r.out);
    });

    test('best two rounds that disagree are NOISY', () {
      final r = compareFiles(
        rounds(_stmts, [1, 1.4, 1.5]),
        rounds(_stmts, [1, 1.01, 1.02]),
      );
      expect(r.code, 3, reason: r.out);
    });

    test('one round per side is shown as such', () {
      final r = compareFiles(
        rounds(_stmts, [1]),
        rounds(_stmts, [1]),
        args: ['--allow-few-rounds'],
      );
      expect(r.code, 0);
      expect(r.out, contains('1 round'));
    });

    test('clean rounds exit 0 and print every statement', () {
      final r = compareFiles(
        rounds(_stmts),
        rounds(_stmts, [1.02, 1.03, 1.04]),
      );
      expect(r.code, 0, reason: r.out);
      expect(r.out, contains('| genreSummaries@S0 |'));
      expect(r.out, contains('6 statements, 0 failed'));
    });

    test('over the limit exits 1, worst ratio first', () {
      final after = rounds({..._stmts, 'songIds.a': 14});
      final r = compareFiles(rounds(_stmts), after);
      expect(r.code, 1);
      expect(r.out.indexOf('songIds.a@S0'), lessThan(r.out.indexOf('genre')));
    });

    test('cold counts: cold over the limit exits 1', () {
      String c(double cold) => logOf(_stmts, cold: {'songIds.a': cold});
      final r = compareFiles([c(10), c(10), c(10)], [c(15), c(15), c(15)]);
      expect(r.code, 1);
      expect(r.out, contains('cold over the limit'));
    });

    test('a statement missing in one round of one side exits 1', () {
      final thin = logOf({'songIds.a': 10, 'write.scanInsert': 100});
      final r = compareFiles(rounds(_stmts), [
        logOf(_stmts),
        thin,
        logOf(_stmts),
      ]);
      expect(r.code, 1, reason: r.out);
      expect(r.out, contains('missing after in a1.log'));
    });

    test('a statement gone from a whole side exits 1', () {
      final reads = {'songIds.a': 10.0, 'genreSummaries': 20.0};
      final r = compareFiles(rounds(reads), rounds({'songIds.a': 10}));
      expect(r.code, 1);
      expect(r.out, contains('missing after'));
    });

    test('a side that lacks a whole part exits 2', () {
      final r = compareFiles(rounds(_stmts), rounds({'songIds.a': 10}));
      expect(r.code, 2);
    });

    test('empty, cut and failed logs exit 2 and name the file', () {
      final ok = rounds(_stmts);
      for (final bad in [
        '',
        logOf(_stmts, end: false),
        logOf(_stmts, problems: 1),
        logOf(_stmts).split('\n').skip(1).join('\n'),
      ]) {
        final r = compareFiles(ok, [ok[0], bad, ok[2]]);
        expect(r.code, 2, reason: bad);
        expect(r.out, contains('a1.log'));
      }
    });

    test('parts must be the same in every log, or the --expect list', () {
      final reads = {'songIds.a': 10.0};
      final both = {...reads, 'write.dupHidingOn': 5.0};
      var r = compareFiles(rounds(both), [
        logOf(both),
        logOf(reads),
        logOf(both),
      ]);
      expect(r.code, 2);
      expect(r.out, contains('a1.log: parts'));
      r = compareFiles(
        rounds(reads),
        rounds(reads),
        args: ['--expect', 'read,write'],
      );
      expect(r.code, 2);
      r = compareFiles(
        rounds(both),
        rounds(both),
        args: ['--expect', 'read,write'],
      );
      expect(r.code, 0, reason: r.out);
    });

    test('only= must agree in every log', () {
      String l(String only) => logOf({'songIds.a': 10}, only: only);
      expect(
        compareFiles(
          [l('songIds'), l('songIds'), l('songIds')],
          [l('songIds'), l('songIds'), l('songIds')],
        ).code,
        0,
      );
      final r = compareFiles(
        [l('songIds'), l('songIds'), l('songIds')],
        [l('songIds'), l('home'), l('songIds')],
      );
      expect(r.code, 2);
    });

    test('fewer than 3 rounds exit 2 unless allowed', () {
      final two = rounds(_stmts, [1, 1]);
      expect(compareFiles(two, two).code, 2);
      expect(compareFiles(two, two, args: ['--allow-few-rounds']).code, 0);
    });

    test('unknown or incomplete arguments exit 2', () {
      expect(
        compareFiles(rounds(_stmts), rounds(_stmts), args: ['--bogus']).code,
        2,
      );
      expect(
        compareFiles(
          rounds(_stmts),
          rounds(_stmts),
          args: ['--before-shap', 'S1'],
        ).code,
        2,
      );
      expect(run([]).code, 2);
    });

    test(
      'rounds that spread more than the limit exit 3, ratio still shown',
      () {
        final noisy = rounds(_stmts, [1, 1.3, 1.4]);
        final r = compareFiles(noisy, rounds(_stmts));
        expect(r.code, 3, reason: r.out);
        expect(r.out, contains('NOISY'));
        expect(r.out, contains('x0.99'));
        // A failure outranks noise.
        expect(
          compareFiles(
            noisy,
            rounds({..._stmts, 'songIds.a': 30}, [1, 1.01, 1.02]),
          ).code,
          1,
        );
      },
    );

    test('a digest or row count mismatch fails for the same shape', () {
      final a = [for (var i = 0; i < 3; i++) logOf(_stmts, digest: 'bb')];
      final r = compareFiles(rounds(_stmts), a);
      expect(r.code, 1);
      expect(r.out, contains('rows differ'));
    });

    test('rounds that disagree about the rows fail', () {
      final b = [logOf(_stmts), logOf(_stmts, digest: 'cc'), logOf(_stmts)];
      expect(compareFiles(b, rounds(_stmts)).code, 1);
    });

    test('the user-playlist add of remote songs is only reported', () {
      final base = {'write.playlistAddRemote': 100.0};
      final r = compareFiles(
        rounds(base),
        rounds({'write.playlistAddRemote': 500.0}),
      );
      expect(r.code, 0, reason: r.out);
      expect(r.out, contains('info'));
    });

    test('extra rounds come as a before / after pair', () {
      final extra = logOf({'songIds.a': 10}, only: 'songIds');
      final both = compareFiles(
        rounds(_stmts),
        rounds(_stmts),
        args: ['--before-extra', 'x.log', '--after-extra', 'y.log'],
        more: {'x.log': extra, 'y.log': extra},
      );
      expect(both.code, 0, reason: both.out);
      expect(both.out, contains('Rounds: 4 before, 4 after'));
      // More rounds on one side only would only lower that side.
      final one = compareFiles(
        rounds(_stmts),
        rounds(_stmts),
        args: ['--after-extra', 'y.log'],
        more: {'y.log': extra},
      );
      expect(one.code, 2);
      expect(one.out, contains('same rounds on both sides'));
    });

    test('a part without controls is NOISY, never a pass', () {
      final r = compareFiles(
        [for (var i = 0; i < 3; i++) logOf(_stmts, controls: false)],
        [for (var i = 0; i < 3; i++) logOf(_stmts, controls: false)],
      );
      expect(r.code, 3, reason: r.out);
      expect(r.out, contains('NONE'));
    });

    test('controls are judged per part: a slow scan stretch is seen', () {
      List<String> side(double scanControl) => [
        for (var i = 0; i < 3; i++)
          logOf(_stmts, controlWarm: {'scan.control.after': scanControl}),
      ];
      final r = compareFiles(side(5), side(8));
      expect(r.code, 3, reason: r.out);
      expect(r.out, contains('Controls scan'));
      expect(r.out, contains('Controls read (1): median ratio warm 1.000'));
    });

    test('the same number of main logs on both sides', () {
      final r = compareFiles(rounds(_stmts), [
        ...rounds(_stmts),
        logOf(_stmts),
      ]);
      expect(r.code, 2);
      expect(r.out, contains('same number'));
    });

    test('--expect is required and a failed test run is refused', () {
      final ok = rounds(_stmts);
      expect(
        run([
          '--before',
          'b0,b1,b2',
          '--after',
          'b0,b1,b2',
        ], read: (_) => ok[0]).code,
        2,
      );
      final failed = '${logOf(_stmts)}\n00:03 +2 -1: Some tests failed.';
      final r = compareFiles(ok, [ok[0], failed, ok[2]]);
      expect(r.code, 2);
      expect(r.out, contains('a1.log'));
    });

    test('controls that moved make the comparison NOISY', () {
      final base = {..._stmts, 'control.playLog': 10.0};
      final moved = compareFiles(
        rounds(base),
        rounds({..._stmts, 'control.playLog': 12.0}),
      );
      expect(moved.code, 3, reason: moved.out);
      expect(moved.out, contains('MOVED'));
      final steady = compareFiles(rounds(base), rounds(base, [1.01, 1.02, 1]));
      expect(steady.code, 0, reason: steady.out);
      expect(steady.out, contains('Controls read (2)'));
    });

    test('two shapes: folder statements are shown, controls follow rows', () {
      String l(String shape, int rows, double folder) => logOf(
        {
          'songIds.a': 10,
          'songIds.folder.deep.title': folder,
          'control.playLog': 5,
          'control.trackArtists': 5,
        },
        shape: shape,
        rows: rows,
        digest: 'x$shape',
        controls: false,
      );
      final args = ['--before-shape', 'S0-105k', '--after-shape', 'S1'];
      final r = compareFiles(
        [for (var i = 0; i < 3; i++) l('S0-105k', 1000, 10)],
        [for (var i = 0; i < 3; i++) l('S1', 1000, 30)],
        args: args,
      );
      expect(r.code, 0, reason: r.out);
      expect(r.out, contains('| info |'));
    });

    test('a write path over the limit on wall time only is NOISY', () {
      final wall = {'write.dupHidingOn': 100.0};
      String l(double ms) => logOf(wall, cpu: {'write.dupHidingOn': 100});
      List<String> side(double ms) => [
        for (var i = 0; i < 3; i++)
          logOf({'write.dupHidingOn': ms}, cpu: {'write.dupHidingOn': 100}),
      ];
      expect(l(0), isNotEmpty);
      final r = compareFiles(side(100), side(170));
      expect(r.code, 3, reason: r.out);
    });

    test('two shapes: rows are shown; over 2 % on 50 rows or more fails', () {
      String l(String shape, int rows) => logOf(
        {'songIds.a': 10},
        shape: shape,
        rows: rows,
        digest: 'x$shape',
        controls: false,
        controlWarm: {'control.playLog': 5},
      );
      List<String> three(String shape, int rows) => [
        for (var i = 0; i < 3; i++) l(shape, rows),
      ];
      final args = ['--before-shape', 'S0-105k', '--after-shape', 'S1'];
      var r = compareFiles(
        three('S0-105k', 1000),
        three('S1', 1010),
        args: args,
      );
      expect(r.code, 0, reason: r.out);
      expect(r.out, contains('1000 / 1010'));
      r = compareFiles(three('S0-105k', 1000), three('S1', 1100), args: args);
      expect(r.code, 1);
      r = compareFiles(three('S0-105k', 10), three('S1', 20), args: args);
      expect(r.code, 0, reason: r.out);
    });

    test('a sub-2 ms statement that triples with a new plan is marked check', () {
      String l(double warm, String plan) =>
          '${logOf({'songIds.a': warm})}\nPLAN stmt=songIds.a shape=S0 plan=$plan';
      final r = compareFiles(
        [for (var i = 0; i < 3; i++) l(0.1, 'SEARCH t USING INDEX i')],
        [for (var i = 0; i < 3; i++) l(0.3, 'SCAN t')],
      );
      expect(r.code, 0, reason: r.out);
      expect(r.out, contains('check'));
    });
  });

  group('cpu time', () {
    test('the new fields are parsed, "-" means none', () {
      final log = parseLog(
        'BENCH stmt=a shape=S0 warm_ms=2 cold_ms=3 warm_cpu_ms=1.5 '
        'cold_cpu_ms=- rows=1 digest=aa\n'
        'BENCH stmt=b shape=S0 warm_ms=2 cold_ms=3 rows=1 digest=aa',
      );
      expect(log.lines[0].warmCpuMs, 1.5);
      expect(log.lines[0].coldCpuMs, isNull);
      expect(log.lines[1].warmCpuMs, isNull);
    });

    test('a load-inflated wall time passes when the CPU time is the same', () {
      final cpu = {'songIds.a': 10.0};
      List<String> side(double wall) => [
        for (var i = 0; i < 3; i++) logOf({'songIds.a': wall}, cpu: cpu),
      ];
      final r = compareFiles(side(10), side(35));
      expect(r.code, 0, reason: r.out);
      expect(r.out, contains('| cpu |'));
      expect(r.out, contains('10.000 / 35.000'));
    });

    test('a CPU regression fails although the wall time looks fine', () {
      List<String> side(double cpu) => [
        for (var i = 0; i < 3; i++)
          logOf({'songIds.a': 10}, cpu: {'songIds.a': cpu}),
      ];
      expect(compareFiles(side(10), side(14)).code, 1);
    });

    test('one round without CPU time falls back to wall time', () {
      final withCpu = logOf({'songIds.a': 10}, cpu: {'songIds.a': 10});
      final without = logOf({'songIds.a': 10});
      final r = compareFiles(
        [withCpu, withCpu, without],
        [withCpu, withCpu, withCpu],
      );
      expect(r.out, contains('| wall |'));
    });

    test('the thread clock counts CPU time, not a wait', () async {
      final spin = ThreadClock.now();
      if (spin == null) return; // no such clock on this platform
      final guard = Stopwatch()..start();
      var x = 0;
      double? cpu;
      while (guard.elapsedMilliseconds < 5000 &&
          ((cpu = ThreadClock.since(spin)) ?? 0) < 20) {
        x++;
      }
      expect(x, greaterThan(0));
      expect(cpu, isNotNull);
      expect(cpu! % 1, isNot(0), reason: 'finer than a scheduler tick');
      final wait = ThreadClock.now();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final waited = ThreadClock.since(wait);
      expect(waited == null || waited < 50, isTrue, reason: '$waited');
    });

    test('BENCH_ONLY matches write ids both ways and drops #n', () {
      BenchConfig only(List<String> p) => BenchConfig(
        enabled: true,
        shapes: const [],
        explicitShape: false,
        part: BenchPart.all,
        scale: 1,
        only: p,
      );
      final c = only(['write.dupHidingOn', 'songListData.all.title#2']);
      expect(c.selects('write.dupHiding'), isTrue);
      expect(c.selectsStatement('write.dupHidingOn'), isTrue);
      expect(c.selectsStatement('write.dupHidingOff'), isFalse);
      expect(c.selects('songListData.all.title'), isTrue);
      expect(c.selectsStatement('songListData.all.title#2'), isTrue);
      expect(c.selectsStatement('songListData.all.title#1'), isFalse);
      expect(c.selects('home.recent'), isFalse);
      expect(only(const []).selects('anything'), isTrue);
    });

    test('the CPU median needs three samples that all have it', () {
      expect(
        medianOf([const Sample(1, 1), const Sample(2, 2), const Sample(3, 3)])
            .cpuMs,
        2,
      );
      expect(
        medianOf([
          const Sample(1, 1),
          const Sample(2, null),
          const Sample(3, 3),
        ]).cpuMs,
        isNull,
      );
      expect(medianOf([const Sample(1, 1), const Sample(2, 2)]).cpuMs, isNull);
    });
  });
}
