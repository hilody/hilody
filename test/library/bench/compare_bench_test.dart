import 'package:flutter_test/flutter_test.dart';

import 'compare_bench.dart';

String bench(
  String stmt,
  double warm, {
  String shape = 'S0',
  double? cold,
  int rows = 10,
  String digest = 'aa',
  String prefix = '',
}) =>
    '${prefix}BENCH stmt=$stmt shape=$shape warm_ms=$warm '
    'cold_ms=${cold ?? '-'} rows=$rows digest=$digest';

Side side(List<String> logs, {String? shape}) =>
    Side([for (final l in logs) parseLog(l)], shape);

void main() {
  group('parseLog', () {
    test('finds lines behind a prefix and joins plan parts', () {
      final log = parseLog(
        [
          bench('a', 1.5, cold: 3, prefix: 'I/flutter (123): '),
          'noise',
          'I/flutter: PLAN stmt=a shape=S0 part=2/2 plan=world',
          'I/flutter: PLAN stmt=a shape=S0 part=1/2 plan=hello ',
        ].join('\n'),
      );
      expect(log.lines.single.warmMs, 1.5);
      expect(log.lines.single.coldMs, 3);
      expect(log.plans['a@S0'], 'hello world');
    });

    test('a write line has no cold time', () {
      final log = parseLog(
        'BENCH stmt=write.scanInsert shape=S0 kind=write warm_ms=10.000 '
        'cold_ms=- rows=5 digest=ff',
      );
      expect(log.lines.single.coldMs, isNull);
      expect(log.lines.single.stmt, 'write.scanInsert');
    });
  });

  group('limits', () {
    test('a read may grow 10 %, a scan 5 %, a hide 25 %', () {
      expect(limitFor('songIds.all.title').allows(100, 110), isTrue);
      expect(limitFor('songIds.all.title').allows(100, 111), isFalse);
      expect(limitFor('write.scanInsert').allows(1000, 1050), isTrue);
      expect(limitFor('write.scanInsert').allows(1000, 1060), isFalse);
      expect(limitFor('write.sourceHide').allows(100, 125), isTrue);
      expect(limitFor('write.dupHidingOn').allows(100, 126), isFalse);
      expect(limitFor('write.savedQueueLocal').allows(100, 111), isFalse);
    });

    test('under 2 ms the allowance is 0.2 ms, not a ratio', () {
      final l = limitFor('x');
      expect(l.allows(0.5, 0.7), isTrue);
      expect(l.allows(0.5, 0.71), isFalse);
      expect(l.allows(1.9, 2.1), isTrue);
      expect(l.allows(2.0, 2.3), isFalse);
    });
  });

  group('compare', () {
    test('median over rounds, spread, and a pass', () {
      final before = side([bench('a', 10), bench('a', 12), bench('a', 11)]);
      final after = side([bench('a', 11), bench('a', 12), bench('a', 11.5)]);
      final rows = compare(before, after, sameShape: true);
      final r = rows.single;
      expect(r.beforeWarm, 11);
      expect(r.afterWarm, 11.5);
      expect(r.spreadBefore, closeTo(18.18, 0.01));
      expect(r.failed, isFalse);
    });

    test('over the limit fails, worst ratio first', () {
      final before = side([bench('a', 10), bench('b', 10)]);
      final after = side([bench('a', 10.5), bench('b', 20)]);
      final rows = compare(before, after, sameShape: true);
      expect(rows.map((r) => r.key), ['b@S0', 'a@S0']);
      expect(rows.first.failed, isTrue);
      expect(rows.last.failed, isFalse);
    });

    test('a statement missing on one side fails', () {
      final rows = compare(
        side([bench('a', 10), bench('b', 10)]),
        side([bench('a', 10)]),
        sameShape: true,
      );
      expect(rows.first.key, 'b@S0');
      expect(rows.first.missing, isTrue);
      expect(rows.first.failed, isTrue);
    });

    test('a digest or row count mismatch fails for the same shape only', () {
      final before = side([bench('a', 10, digest: 'aa')]);
      final after = side([bench('a', 10, digest: 'bb')]);
      expect(compare(before, after, sameShape: true).single.failed, isTrue);
      expect(compare(before, after, sameShape: false).single.failed, isFalse);
      final rowsAfter = side([bench('a', 10, rows: 11)]);
      expect(compare(before, rowsAfter, sameShape: true).single.failed, isTrue);
    });

    test('rounds that disagree about the rows fail', () {
      final before = side([bench('a', 10), bench('a', 10, digest: 'cc')]);
      final after = side([bench('a', 10)]);
      expect(compare(before, after, sameShape: true).single.failed, isTrue);
    });

    test('shape filters pair a statement across two shapes', () {
      final before = side([
        bench('a', 10, shape: 'S0-105k'),
        bench('a', 99, shape: 'S0'),
      ], shape: 'S0-105k');
      final after = side([bench('a', 10.5, shape: 'S1')], shape: 'S1');
      final rows = compare(before, after, sameShape: false);
      expect(rows.single.key, 'a');
      expect(rows.single.failed, isFalse);
    });

    test('cold is judged in its own column and does not fail the row', () {
      final rows = compare(
        side([bench('a', 10, cold: 20)]),
        side([bench('a', 10, cold: 40)]),
        sameShape: true,
      );
      expect(rows.single.coldOk, isFalse);
      expect(rows.single.failed, isFalse);
    });

    test('a changed plan is reported, not failed', () {
      final b = parseLog('${bench('a', 1)}\nPLAN stmt=a shape=S0 plan=SCAN t');
      final a = parseLog(
        '${bench('a', 1)}\nPLAN stmt=a shape=S0 plan=SEARCH t USING INDEX i',
      );
      final r = compare(
        Side([b], null),
        Side([a], null),
        sameShape: true,
      ).single;
      expect(r.planChanged, isTrue);
      expect(r.failed, isFalse);
    });
  });

  test('the markdown has a row per statement and a summary', () {
    final rows = compare(
      side([bench('a', 10, cold: 5)]),
      side([bench('a', 30, cold: 5)]),
      sameShape: true,
    );
    final md = renderMarkdown(rows, beforeRounds: 1, afterRounds: 1);
    expect(md, contains('| a@S0 | 10.000 | 30.000 | x3.00 |'));
    expect(md, contains('1 statements, 1 failed'));
  });
}
