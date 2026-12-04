import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/browse/flat_merge.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';

import 'browse_test_support.dart';

List<String> _ids(TabLoaded t) => [
  for (final c in (t.content as TabFlat).cards) c.id,
];

void main() {
  test('the first page drops repeated cards and keeps next and rank', () {
    final t = firstFlat(flatPage(['a', 'b', 'a'], next: 'n1', ranked: true));
    expect(_ids(t), ['a', 'b']);
    expect((t.content as TabFlat).ranked, isTrue);
    expect(t.next, 'n1');
    expect(t.rowsLoaded, 2);
    expect(t.seenNext, {'n1'});
  });

  test('an empty list has no next', () {
    final t = firstFlat(const OnlinePage(flat: true, next: 'n1'));
    expect(_ids(t), isEmpty);
    expect(t.next, isNull);
  });

  test('a later page appends only new cards', () {
    final first = firstFlat(flatPage(['a', 'b'], next: 'n1'));
    final t = mergeFlat(first, flatPage(['b', 'c'], next: 'n2'));
    expect(_ids(t), ['a', 'b', 'c']);
    expect(t.next, 'n2');
    expect(t.pagesLoaded, 2);
    expect(t.seenNext, {'n1', 'n2'});
  });

  test('a page that adds nothing stops paging', () {
    final first = firstFlat(flatPage(['a'], next: 'n1'));
    final t = mergeFlat(first, flatPage(['a'], next: 'n2'));
    expect(t.next, isNull);
  });

  test('a next already followed stops paging (a looping plugin)', () {
    final first = firstFlat(flatPage(['a'], next: 'n1'));
    final t = mergeFlat(first, flatPage(['b'], next: 'n1'));
    expect(_ids(t), ['a', 'b']);
    expect(t.next, isNull);
  });

  test('a page without next ends the list', () {
    final first = firstFlat(flatPage(['a'], next: 'n1'));
    expect(mergeFlat(first, flatPage(['b'])).next, isNull);
  });

  test('stops after $maxFlatPages pages', () {
    var t = firstFlat(flatPage(['0'], next: 'n0'));
    for (var i = 1; i < maxFlatPages - 1; i++) {
      t = mergeFlat(t, flatPage(['$i'], next: 'n$i'));
    }
    expect(t.pagesLoaded, maxFlatPages - 1);
    expect(t.next, isNotNull);
    t = mergeFlat(t, flatPage(['last'], next: 'more'));
    expect(t.pagesLoaded, maxFlatPages);
    expect(t.next, isNull);
  });

  test('stops at $maxFlatRows rows', () {
    final first = firstFlat(
      flatPage([for (var i = 0; i < 600; i++) 'a$i'], next: 'n1'),
    );
    expect(first.next, 'n1');
    final t = mergeFlat(
      first,
      flatPage([for (var i = 0; i < 600; i++) 'b$i'], next: 'n2'),
    );
    expect(t.rowsLoaded, 1200);
    expect(t.next, isNull);
  });
}
