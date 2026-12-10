import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/browse/list_sections.dart';

void main() {
  final a = SectionKey.letter('A');
  final b = SectionKey.letter('B');

  SectionKey keyOf(String s) => SectionKey.letter(s[0].toUpperCase());

  test('an empty list has no runs and total 0', () {
    final s = ListSections.ofItems<String>([], keyOf);
    expect(s.runs, isEmpty);
    expect(s.total, 0);
    expect(s, ListSections.none);
  });

  test('one item is one run', () {
    final s = ListSections.ofItems(['apple'], keyOf);
    expect(s.runs, [SectionRun(a, 0, 1)]);
    expect(s.total, 1);
  });

  test('all in one group make one run', () {
    final s = ListSections.ofItems(['a', 'ab', 'ac'], keyOf);
    expect(s.runs, [SectionRun(a, 0, 3)]);
  });

  test('neighbours merge, first indexes accumulate', () {
    final s = ListSections.ofItems(['a', 'aa', 'b', 'bb', 'bc', 'c'], keyOf);
    expect(s.runs, [
      SectionRun(a, 0, 2),
      SectionRun(b, 2, 3),
      SectionRun(SectionKey.letter('C'), 5, 1),
    ]);
    expect(s.total, 6);
  });

  test('a key that comes back later keeps a run of its own', () {
    final s = ListSections.ofItems(['a', 'b', 'a'], keyOf);
    expect(s.runs, [
      SectionRun(a, 0, 1),
      SectionRun(b, 1, 1),
      SectionRun(a, 2, 1),
    ]);
    expect(s.total, 3);
  });

  test('fromBuckets merges neighbours and skips empty buckets', () {
    final s = ListSections.fromBuckets([
      (key: SectionKey.other, count: 2),
      (key: SectionKey.other, count: 3),
      (key: a, count: 0),
      (key: a, count: 4),
    ]);
    expect(s.runs, [SectionRun(SectionKey.other, 0, 5), SectionRun(a, 5, 4)]);
    expect(s.total, 9);
  });

  test('keys compare by value', () {
    expect(SectionKey.letter('A'), SectionKey.letter('A'));
    expect(SectionKey.month(2026, 1), isNot(SectionKey.month(2026, 2)));
    expect(SectionKey.other, isNot(SectionKey.missing));
    expect(SectionKey.year(2000), isNot(SectionKey.disc(2000)));
  });
}
