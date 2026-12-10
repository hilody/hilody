import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/browse/section_keys.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';

void main() {
  group('sectionRankOf', () {
    test('a to z rank 1', () {
      expect(sectionRankOf('a'), 1);
      expect(sectionRankOf('z'), 1);
      expect(sectionRankOf('apple'), 1);
    });

    test('digits and ASCII symbols around the letters rank 0', () {
      for (final s in ['0', '9', '(intro)', '{x}', '~', '`', '@', ' a', '_']) {
        expect(sectionRankOf(s), 0, reason: s);
      }
    });

    test('folded accents land in a to z', () {
      expect(sectionRankOf(sortForm('Ärger')), 1);
      expect(sectionRankOf(sortForm('Đen')), 1);
    });

    test('kana, Hangul, CJK, emoji and empty rank 0', () {
      for (final s in ['あ', '夜に駆ける', '한국어', '😀', '', 'я']) {
        expect(sectionRankOf(sortForm(s)), 0, reason: s);
      }
    });
  });

  group('compareSortForms', () {
    test('the # group comes before a to z', () {
      expect(compareSortForms('1999', 'apple'), lessThan(0));
      expect(compareSortForms('{x}', 'apple'), lessThan(0));
      expect(compareSortForms('apple', '夜'), greaterThan(0));
    });

    test('inside a group it is code point order', () {
      expect(compareSortForms('(a', '1'), lessThan(0));
      expect(compareSortForms('a', 'b'), lessThan(0));
      expect(compareSortForms('x', 'x'), 0);
    });
  });
}
