import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/paging/card_page_merge.dart';

OnlineCard c(String id, [OnlineCardKind kind = OnlineCardKind.track]) =>
    OnlineCard(kind: kind, id: id, title: id);

List<OnlineCard> many(String prefix, int n) => [
  for (var i = 0; i < n; i++) c('$prefix$i'),
];

void main() {
  test('the first page drops repeats, first wins, and keeps its token', () {
    final m = firstCardPage([c('a'), c('b'), c('a')], 'p2');
    expect(m.cards.map((x) => x.id), ['a', 'b']);
    expect(m.next, 'p2');
    expect(m.capped, isFalse);
    expect(m.pages, 1);
    expect(m.seenNext, {'p2'});
  });

  test('an empty first page ends paging', () {
    final m = firstCardPage(const [], 'p2');
    expect(m.next, isNull);
    expect(m.capped, isTrue);
  });

  test('a later page appends new cards and moves on', () {
    final m = mergeCardPage(
      loaded: [c('a')],
      seenNext: {'p2'},
      pages: 1,
      page: [c('b'), c('a')],
      pageNext: 'p3',
    );
    expect(m.cards.map((x) => x.id), ['a', 'b']);
    expect(m.next, 'p3');
    expect(m.pages, 2);
    expect(m.seenNext, {'p2', 'p3'});
  });

  test('the same id of another kind is another card', () {
    final m = mergeCardPage(
      loaded: [c('a')],
      seenNext: const {},
      pages: 1,
      page: [c('a', OnlineCardKind.album)],
      pageNext: null,
    );
    expect(m.cards, hasLength(2));
  });

  test('no next token: the end, not capped', () {
    final m = mergeCardPage(
      loaded: [c('a')],
      seenNext: const {},
      pages: 1,
      page: [c('b')],
      pageNext: null,
    );
    expect(m.next, isNull);
    expect(m.capped, isFalse);
  });

  test('a token followed before stops paging, capped', () {
    final m = mergeCardPage(
      loaded: [c('a')],
      seenNext: {'p2'},
      pages: 2,
      page: [c('b')],
      pageNext: 'p2',
    );
    expect(m.next, isNull);
    expect(m.capped, isTrue);
    expect(m.cards, hasLength(2));
  });

  test('a page with nothing new stops paging, capped', () {
    final m = mergeCardPage(
      loaded: [c('a')],
      seenNext: const {},
      pages: 1,
      page: [c('a')],
      pageNext: 'p9',
    );
    expect(m.next, isNull);
    expect(m.capped, isTrue);
  });

  test('page 50 stops paging, page 49 does not', () {
    CardPageMerge at(int pages) => mergeCardPage(
      loaded: [c('a')],
      seenNext: const {},
      pages: pages,
      page: [c('b$pages')],
      pageNext: 'x$pages',
    );
    expect(at(48).next, 'x48');
    expect(at(49).next, isNull);
    expect(at(49).capped, isTrue);
  });

  test('999 rows go on, 1000 rows stop', () {
    CardPageMerge with_(int n) => mergeCardPage(
      loaded: many('l', n - 1),
      seenNext: const {},
      pages: 2,
      page: [c('new')],
      pageNext: 'more',
    );
    expect(with_(999).next, 'more');
    expect(with_(1000).next, isNull);
    expect(with_(1000).capped, isTrue);
  });

  test('a first page of 1000 cards stops paging', () {
    final m = firstCardPage(many('x', 1000), 'p2');
    expect(m.next, isNull);
    expect(m.capped, isTrue);
  });

  test('the inputs are not changed', () {
    final loaded = [c('a')];
    final seen = {'p2'};
    mergeCardPage(
      loaded: loaded,
      seenNext: seen,
      pages: 1,
      page: [c('b')],
      pageNext: 'p3',
    );
    expect(loaded, hasLength(1));
    expect(seen, {'p2'});
  });
}
