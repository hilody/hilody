import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'paired_format.dart';
import 'paired_report.dart';
import 'query_capture.dart';

PairedSamples _s(List<double> b, List<double> a) => PairedSamples(b, a);

/// [n] pairs of a baseline [base] ms and the ratios [ratios] cycled.
PairedSamples _ratios(double base, List<double> ratios, {int n = 15}) => _s(
  List.filled(n, base),
  [for (var i = 0; i < n; i++) base * ratios[i % ratios.length]],
);

void main() {
  group('verdict', () {
    test('a clear pass and a clear fail', () {
      expect(
        judge('songIds.all', Measure(_ratios(10, [1.02]))).verdict,
        Verdict.ok,
      );
      expect(
        judge('songIds.all', Measure(_ratios(10, [1.3]))).verdict,
        Verdict.over,
      );
    });

    test('limits follow limitFor: the scan allows 5 %, a hide 25 %', () {
      final m = Measure(_ratios(10, [1.08]));
      expect(judge('write.scanInsert', m).verdict, Verdict.over);
      expect(judge('write.sourceHide', m).verdict, Verdict.ok);
    });

    test('under 2 ms the absolute +0.2 ms on the medians decides', () {
      // 1.0 -> 1.15 is +15 % but only 0.15 ms: allowed.
      expect(
        judge('songIds.x', Measure(_ratios(1.0, [1.15]))).verdict,
        Verdict.ok,
      );
      expect(
        judge('songIds.x', Measure(_ratios(1.0, [1.5]))).verdict,
        Verdict.over,
      );
    });

    test('a statement with no limit is only shown', () {
      expect(
        judge('write.playlistAddRemote', Measure(_ratios(10, [3]))).verdict,
        Verdict.info,
      );
      expect(
        judge('control.playLog', Measure(_ratios(10, [3]))).verdict,
        Verdict.info,
      );
    });

    test('cold over its limit fails even when warm passes', () {
      final r = judge(
        'songIds.x',
        Measure(_ratios(10, [1.0]), cold: _ratios(10, [1.4])),
      );
      expect(r.verdict, Verdict.over);
    });
  });

  group('UNSURE', () {
    // The limit (1.10) lies between q1 and q3 and the median is within 0.03.
    final close = _ratios(10, [1.0, 1.08, 1.09, 1.11, 1.12, 1.2]);

    test(
      'is reported when the quartiles straddle the limit near the median',
      () {
        expect(judge('songIds.x', Measure(close)).verdict, Verdict.unsure);
      },
    );

    test('is not reported when the median is far from the limit', () {
      expect(
        judge('songIds.x', Measure(_ratios(10, [1.0, 1.01, 1.2]))).verdict,
        Verdict.ok,
      );
    });

    test('reruns once with 3x the pairs and decides by the median', () async {
      final asked = <int>[];
      final r = await decide('songIds.x', (p) async {
        asked.add(p);
        return Measure(_ratios(10, [1.0, 1.08, 1.09, 1.11, 1.12, 1.2], n: p));
      }, pairs: 15);
      expect(asked, [15, 45]);
      expect(r.rerun, isTrue);
      expect(r.verdict, anyOf(Verdict.ok, Verdict.over));
    });

    test('a decided first run is not repeated', () async {
      final asked = <int>[];
      final r = await decide('songIds.x', (p) async {
        asked.add(p);
        return Measure(_ratios(10, [1.0], n: p));
      }, pairs: 15);
      expect(asked, [15]);
      expect(r.rerun, isFalse);
    });
  });

  group('whole-write judgement', () {
    // SQL grows 0.5 ms (+5 % of a 10 ms SQL time) but the whole write takes
    // 100 ms with Dart code: 0.5 %. And the other way round.
    test('uses the Dart-inclusive time as the base', () {
      final m = Measure(_s(List.filled(15, 10.0), List.filled(15, 12.0)));
      expect(
        judge('write.savedQueueLocal', m, dartMs: 100).verdict,
        Verdict.ok,
      );
      expect(
        judge('write.savedQueueLocal', m, dartMs: 10).verdict,
        Verdict.over,
      );
    });

    test('a dump without the time is a failure', () {
      final r = judge('write.playlistAddLocal', Measure(_ratios(10, [1.0])));
      expect(r.failed, isTrue);
      expect(r.failures.single, contains('Dart-inclusive'));
    });

    test('other writes are judged by the SQL ratio', () {
      expect(
        judge('write.scanReread', Measure(_ratios(10, [1.2]))).verdict,
        Verdict.over,
      );
    });

    test('the line prints both numbers', () {
      final line = judge(
        'write.savedQueueRemote',
        Measure(_s(List.filled(15, 10.0), List.filled(15, 11.0))),
        dartMs: 50,
        statements: 4,
      ).line();
      expect(line, contains('sql_ratio=1.100'));
      expect(line, contains('dart_ms=50.000'));
      expect(line, contains('dart_share=0.020'));
      expect(line, contains('stmts=4'));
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

  test('summary counts failures and the control drift', () {
    final reports = [
      judge('songIds.a', Measure(_ratios(10, [1.5]))),
      judge('songIds.b', Measure(_ratios(10, [1.0]))),
      judge('control.playLog', Measure(_ratios(10, [1.02]))),
    ];
    final lines = summary(
      reports,
      sqlite: '3.50.0',
      wall: const Duration(seconds: 5),
    );
    expect(lines.first, contains('statements=3 failed=1'));
    expect(lines.first, contains('sqlite=3.50.0'));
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
      reads: [
        DumpRead('a', DumpStatement(true, 'SELECT ?', [1, 'x', null, 2.5])),
      ],
      chains: [
        [
          DumpStep('setup.x', [DumpStatement(false, 'DELETE FROM t', [])]),
          DumpStep('write.y', [], dartMs: 1.5, dartClock: 'cpu'),
        ],
      ],
    );

    test('round-trips', () {
      final back = PairedDump.parse(jsonEncode(sample().toJson()));
      expect(back.shape, 'S0');
      expect(back.reads.single.statement.args, [1, 'x', null, 2.5]);
      expect(back.chains.single[0].timed, isFalse);
      expect(back.chains.single[1].dartMs, 1.5);
    });

    test('refuses another version', () {
      expect(
        () => PairedDump.parse('{"version": 99}'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
