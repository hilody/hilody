import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

KFastScrollSections _runs(List<(String, int)> spec) {
  var at = 0;
  final out = <KFastScrollSection>[];
  for (final (label, count) in spec) {
    out.add(KFastScrollSection(label: label, firstIndex: at, count: count));
    at += count;
  }
  return KFastScrollSections(sections: out);
}

void main() {
  test('no sections: nothing to find', () {
    final s = KFastScrollSections(sections: const []);
    expect(s.isEmpty, isTrue);
    expect(s.total, 0);
    expect(s.labelAt(0), isNull);
    expect(s.sectionIndexAt(5), -1);
  });

  test('one section holds every row, even out of range', () {
    final s = _runs([('A', 10)]);
    expect(s.total, 10);
    expect(s.labelAt(0), 'A');
    expect(s.labelAt(9), 'A');
    expect(s.labelAt(500), 'A');
    expect(s.labelAt(-3), 'A');
  });

  test('the boundary row belongs to the section that starts there', () {
    final s = _runs([('#', 2), ('A', 3), ('B', 1)]);
    expect(s.labelAt(1), '#');
    expect(s.labelAt(2), 'A');
    expect(s.labelAt(4), 'A');
    expect(s.labelAt(5), 'B');
    expect(s.sectionIndexAt(5), 2);
    expect(s.total, 6);
  });

  test('looks a section up by label', () {
    final s = _runs([('#', 2), ('A', 3)]);
    expect(s.sectionIndexOfLabel('A'), 1);
    expect(s.sectionIndexOfLabel('Z'), -1);
  });

  test('100k rows in 3000 sections: every row finds its section', () {
    final spec = [
      for (var i = 0; i < 3000; i++)
        ('g$i', i < 2999 ? 33 : 100000 - 33 * 2999),
    ];
    final s = _runs(spec);
    expect(s.total, 100000);
    for (final row in [0, 32, 33, 49999, 99999]) {
      final i = s.sectionIndexAt(row);
      final run = s.sections[i];
      expect(row >= run.firstIndex && row < run.firstIndex + run.count, isTrue);
    }
  });
}
