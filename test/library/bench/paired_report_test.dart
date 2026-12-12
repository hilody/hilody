import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'bench_compare.dart' show limitFor;
import 'paired_format.dart';
import 'paired_replay.dart' show evenPairs;
import 'paired_report.dart';
import 'query_capture.dart';

PairedSamples _s(List<double> b, List<double> a) => PairedSamples(b, a);

/// [n] pairs of baseline [base] ms whose ratios are `exp(log(centre) + noise)`
/// with normal noise of spread [sigma] (fixed seed, so the test is stable).
PairedSamples _noisy(
  math.Random rnd,
  double centre,
  double sigma, {
  int n = 16,
  double base = 10,
}) {
  double normal() =>
      math.sqrt(-2 * math.log(1 - rnd.nextDouble())) *
      math.cos(2 * math.pi * rnd.nextDouble());
  return _s(List.filled(n, base), [
    for (var i = 0; i < n; i++) base * centre * math.exp(sigma * normal()),
  ]);
}

PairedSamples _flat(double ratio, {int n = 16}) =>
    _s(List.filled(n, 10), List.filled(n, 10 * ratio));

void main() {
  group('interval ranks', () {
    test('match the order statistics of the binomial', () {
      expect(intervalRanks(9), (2, 8));
      expect(intervalRanks(10), (2, 9));
      expect(intervalRanks(15), (4, 12));
      expect(intervalRanks(16), (4, 13));
      expect(intervalRanks(45), (16, 30));
      expect(intervalRanks(48), (17, 32));
    });

    test('fewer than 9 pairs have no interval', () {
      expect(() => intervalRanks(8), throwsArgumentError);
    });
  });

  group('verdict', () {
    test('a clear pass and a clear fail', () {
      expect(judge('songIds.all', Measure(_flat(1.02))).verdict, Verdict.ok);
      expect(judge('songIds.all', Measure(_flat(1.3))).verdict, Verdict.over);
    });

    test('limits follow limitFor: the scan 5 %, a hide 25 %', () {
      final m = Measure(_flat(1.08));
      expect(judge('write.scanInsert', m, sqlShare: 1).verdict, Verdict.over);
      expect(judge('write.sourceHide', m).verdict, Verdict.ok);
    });

    test('under 2 ms the absolute +0.2 ms decides', () {
      PairedSamples tiny(double after) =>
          _s(List.filled(16, 1.0), List.filled(16, after));
      expect(judge('songIds.x', Measure(tiny(1.15))).verdict, Verdict.ok);
      expect(judge('songIds.x', Measure(tiny(1.5))).verdict, Verdict.over);
    });

    test('a statement with no limit is only shown', () {
      expect(
        judge('write.playlistAddRemote', Measure(_flat(3))).verdict,
        Verdict.info,
      );
      expect(judge('control.playLog', Measure(_flat(3))).verdict, Verdict.info);
    });

    test('cold over its limit fails even when warm passes', () {
      final r = judge('songIds.x', Measure(_flat(1.0), cold: _flat(1.4)));
      expect(r.verdict, Verdict.over);
    });

    test('the point value is the mean of the two orders', () {
      // Before-first pairs (even index) say 1.0, after-first pairs 1.2.
      final s = _s(List.filled(16, 10), [
        for (var i = 0; i < 16; i++) i.isEven ? 10.0 : 12.0,
      ]);
      expect(
        Judgement.ratio(s, limitFor('songIds.x')!).mid,
        closeTo(1.1, 1e-9),
      );
    });
  });

  group('noisy pairs', () {
    test('equal code is almost never OVER and wide pairs are UNSURE', () {
      final rnd = math.Random(7);
      var over = 0, ok = 0;
      for (var t = 0; t < 300; t++) {
        final v = judge('songIds.x', Measure(_noisy(rnd, 1.0, 0.2))).verdict;
        if (v == Verdict.over) over++;
        if (v == Verdict.ok) ok++;
      }
      // The interval has ~96 % confidence, one side: about 2 % false OVER.
      expect(over, lessThanOrEqualTo(300 * 0.05));
      // Pairs 20 % wide cannot show 10 %: most are undecided, not OK.
      expect(ok, lessThan(300 * 0.5));
    });

    test('a noisy +15 % is never OK', () {
      final rnd = math.Random(11);
      for (var t = 0; t < 300; t++) {
        final v = judge('songIds.x', Measure(_noisy(rnd, 1.15, 0.2))).verdict;
        expect(v, isNot(Verdict.ok), reason: 'trial $t');
      }
    });

    test('quiet pairs decide both ways', () {
      final rnd = math.Random(3);
      expect(
        judge('songIds.x', Measure(_noisy(rnd, 1.0, 0.01))).verdict,
        Verdict.ok,
      );
      expect(
        judge('songIds.x', Measure(_noisy(rnd, 1.15, 0.01))).verdict,
        Verdict.over,
      );
    });

    test('a wide A/A median of 1.05 is not OK', () {
      final rnd = math.Random(5);
      final v = judge('songIds.x', Measure(_noisy(rnd, 1.05, 0.25))).verdict;
      expect(v, isNot(Verdict.over));
    });
  });

  group('rerun', () {
    test(
      'an undecided statement is measured once more with 3x pairs',
      () async {
        final asked = <int>[];
        final rnd = math.Random(2);
        final r = await decide('songIds.x', (p) async {
          asked.add(p);
          return Measure(_noisy(rnd, 1.08, 0.3, n: p));
        }, pairs: 16);
        expect(asked, [16, 48]);
        expect(r.rerun, isTrue);
      },
    );

    test('still undecided is UNSURE and a failure', () async {
      final r = await decide(
        'songIds.x',
        (p) async => Measure(
          _s(List.filled(p, 10), [
            for (var i = 0; i < p; i++) i.isEven ? 8.0 : 14.0,
          ]),
        ),
        pairs: 16,
      );
      expect(r.verdict, Verdict.unsure);
      final f = failuresOf([r], const []);
      expect(f.single, contains('not decided'));
      expect(f.single, contains('BENCH_ONLY=songIds.x'));
    });

    test('a decided first run is not repeated', () async {
      final asked = <int>[];
      final r = await decide('songIds.x', (p) async {
        asked.add(p);
        return Measure(_flat(1.0, n: p));
      }, pairs: 16);
      expect(asked, [16]);
      expect(r.rerun, isFalse);
    });
  });

  group('whole-write judgement by the SQL share', () {
    // SQL grows 20 %: with a share of 0.3 the whole write grows 6 %.
    final m = Measure(_flat(1.2));

    test('the growth is (ratio - 1) * share', () {
      final r = judge('write.savedQueueLocal', m, sqlShare: 0.3);
      expect(r.growth!.mid, closeTo(0.06, 1e-9));
      expect(r.verdict, Verdict.ok);
      expect(
        judge('write.savedQueueLocal', m, sqlShare: 0.8).verdict,
        Verdict.over,
      );
    });

    test('the scan is judged the same way against +5 %', () {
      expect(judge('write.scanInsert', m, sqlShare: 0.2).verdict, Verdict.ok);
      expect(judge('write.scanReread', m, sqlShare: 0.4).verdict, Verdict.over);
    });

    test('a dump without the share is a failure', () {
      final r = judge('write.playlistAddLocal', m);
      expect(r.failed, isTrue);
      expect(r.failures.single, contains('SQL share'));
    });

    test('the line prints the SQL ratio, the share and the growth', () {
      final line = judge(
        'write.savedQueueRemote',
        Measure(_flat(1.1)),
        sqlShare: 0.5,
        statements: 4,
      ).line();
      expect(line, contains('sql_ratio=1.100'));
      expect(line, contains('share=0.500'));
      expect(line, contains('growth=0.050'));
      expect(line, contains('stmts=4'));
    });

    test('other writes are judged by the SQL ratio', () {
      expect(
        judge('write.dupHidingOn', Measure(_flat(1.4))).verdict,
        Verdict.over,
      );
    });
  });

  group('checks between the two dumps', () {
    test('ids on one side only are failures', () {
      final f = idMismatches({'a', 'b'}, {'b', 'c'});
      expect(f, hasLength(2));
      expect(f.join(), contains('a: only in the before'));
      expect(f.join(), contains('c: only in the after'));
      expect(idMismatches({'a'}, {'a'}), isEmpty);
    });

    test('rows or digest that differ are a failure', () {
      const a = StatementResult(3, 'aa');
      expect(resultMismatch(a, const StatementResult(3, 'aa')), isNull);
      expect(
        resultMismatch(a, const StatementResult(3, 'bb')),
        contains('rows'),
      );
      expect(resultMismatch(a, const StatementResult(4, 'aa')), contains('4/'));
    });
  });

  group('controls', () {
    StatementReport control(String id, double ratio) =>
        judge(id, Measure(_flat(ratio), cold: _flat(ratio)));

    test('inside 0.97-1.03 nothing is said', () {
      final r = [control('control.playLog', 1.02), control('control.x', 0.99)];
      expect(failuresOf(r, const []), isEmpty);
      expect(controlDrift(r).count, 2);
    });

    test('outside it nothing is decided', () {
      final r = [control('control.playLog', 1.08), control('control.x', 1.06)];
      expect(failuresOf(r, const []).single, contains('controls moved'));
    });

    test('two shapes use only the play controls', () {
      final r = [control('control.playLog', 1.0), control('control.x', 1.2)];
      expect(failuresOf(r, const [], sameShape: false), isEmpty);
    });
  });

  test('summary counts failures and shows the control drift', () {
    final reports = [
      judge('songIds.a', Measure(_flat(1.5))),
      judge('songIds.b', Measure(_flat(1.0))),
      judge('control.playLog', Measure(_flat(1.02))),
    ];
    final lines = summary(
      reports,
      sqlite: 'replay_sqlite=3.50.0',
      wall: const Duration(seconds: 5),
    );
    expect(lines.first, contains('statements=3 failed=1'));
    expect(lines.first, contains('replay_sqlite=3.50.0'));
    expect(
      lines.join('\n'),
      contains('PAIR failure songIds.a: over its limit'),
    );
    expect(lines.last, contains('warm_ratio=1.020'));
  });

  group('dump format', () {
    PairedDump sample() => const PairedDump(
      shape: 'S0',
      counts: {'tracks': 5},
      sqlite: '3.50.0',
      schemaHash: 'abc',
      commit: 'c1',
      reads: [
        DumpRead('a', DumpStatement(true, 'SELECT ?', [1, 'x', null, 2.5])),
      ],
      chains: [
        [
          DumpStep('setup.x', [DumpStatement(false, 'SELECT ?', [])]),
          DumpStep('write.y', [], sqlShare: 0.4),
        ],
      ],
    );

    test('round-trips, each SQL text stored once', () {
      final text = sample().encode();
      expect((jsonDecode(text) as Map)['sqls'], ['SELECT ?']);
      final back = PairedDump.parse(text);
      expect(back.shape, 'S0');
      expect(back.commit, 'c1');
      expect(back.schemaHash, 'abc');
      expect(back.reads.single.statement.args, [1, 'x', null, 2.5]);
      expect(back.reads.single.statement.sql, 'SELECT ?');
      expect(back.chains.single[0].timed, isFalse);
      expect(back.chains.single[1].sqlShare, 0.4);
    });

    test('refuses another version', () {
      expect(
        () => PairedDump.parse('{"version": 1}'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  test('pair counts are made even and at least 10', () {
    expect(evenPairs(9), 10);
    expect(evenPairs(15), 16);
    expect(evenPairs(16), 16);
    expect(evenPairs(2), 10);
  });
}
