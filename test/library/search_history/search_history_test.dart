import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/search_history/search_history.dart';

SearchHistory of(List<String> qs) {
  var h = const SearchHistory();
  for (final q in qs) {
    h = h.record(q);
  }
  return h;
}

void main() {
  test('newest first', () {
    expect(of(['Blinding Lights', 'Levitating']).entries, [
      'Levitating',
      'Blinding Lights',
    ]);
  });

  test('trims and ignores blanks', () {
    final h = of(['  Shape of You  ']);
    expect(h.entries, ['Shape of You']);
    expect(identical(h.record('   '), h), isTrue);
  });

  test('equal after folding keeps the newest spelling first', () {
    expect(of(['Beyoncé', 'Levitating', 'beyonce']).entries, [
      'beyonce',
      'Levitating',
    ]);
    expect(of(['Ed Sheeran', 'ed sheeran']).entries, ['ed sheeran']);
  });

  test('inner runs of spaces count as one: the newest spelling wins', () {
    final h = of(['Shape of You', 'Shape  of You']);
    expect(h.entries, ['Shape  of You']);
    expect(of(['Shape  of You', 'Shape of You']).entries, ['Shape of You']);
  });

  test('keeps at most 20', () {
    final h = of([for (var i = 0; i < 25; i++) 'song $i']);
    expect(h.entries.length, maxSearchHistory);
    expect(h.entries.first, 'song 24');
    expect(h.entries.last, 'song 5');
  });

  test('a query over 500 runes is not recorded', () {
    final h = of(['a']);
    expect(identical(h.record('x' * 501), h), isTrue);
    expect(h.record('x' * 500).entries.length, 2);
  });

  test('remove gives the index; absent gives -1', () {
    final h = of(['a', 'b', 'c']); // c b a
    final (next, i) = h.remove('b');
    expect(i, 1);
    expect(next.entries, ['c', 'a']);
    final (same, none) = h.remove('zzz');
    expect(none, -1);
    expect(identical(same, h), isTrue);
  });

  test('restore puts it back at its index, or at the end', () {
    final h = of(['a', 'b', 'c']);
    final (next, i) = h.remove('b');
    expect(next.restore('b', i).entries, ['c', 'b', 'a']);
    expect(next.restore('b', 99).entries, ['c', 'a', 'b']);
    expect(next.restore('b', -3).entries, ['b', 'c', 'a']);
  });

  test('restore does nothing when an equal entry exists', () {
    final h = of(['Beyoncé']);
    expect(identical(h.restore('beyonce', 0), h), isTrue);
  });

  test('restore keeps the cap', () {
    final h = of([for (var i = 0; i < 20; i++) 'song $i']);
    expect(h.restore('old', 3).entries.length, maxSearchHistory);
  });

  test('clear', () {
    expect(of(['a', 'b']).clear().entries, isEmpty);
  });

  group('decode never throws', () {
    test('non-lists', () {
      expect(SearchHistory.decode(null).entries, isEmpty);
      expect(SearchHistory.decode({'a': 1}).entries, isEmpty);
      expect(SearchHistory.decode('x').entries, isEmpty);
    });

    test('mixed list keeps the usable strings in order', () {
      final h = SearchHistory.decode([
        'Levitating',
        3,
        null,
        '  ',
        'Shape of You',
      ]);
      expect(h.entries, ['Levitating', 'Shape of You']);
    });

    test('25 entries are capped to the newest 20', () {
      final h = SearchHistory.decode([for (var i = 0; i < 25; i++) 'song $i']);
      expect(h.entries.length, 20);
      expect(h.entries.first, 'song 0');
    });

    test('a 600-rune item is dropped', () {
      expect(SearchHistory.decode(['x' * 600, 'ok']).entries, ['ok']);
    });

    test('duplicates fold', () {
      expect(SearchHistory.decode(['Beyoncé', 'beyonce']).entries, ['Beyoncé']);
    });

    test('round trip', () {
      final h = of(['a', 'b']);
      expect(SearchHistory.decode(h.encode()).entries, h.entries);
    });
  });
}
