import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_page.dart';
import 'package:kanaru/src/online/state/search/play_queue_cards.dart';

import 'search_test_support.dart';

void main() {
  final sections = [
    section(SectionLayout.top, [card('a')]),
    section(SectionLayout.shelf, [card('x'), card('y')]),
    section(SectionLayout.list, [
      card('b'),
      card('al1', OnlineCardKind.album),
      card('a'), // repeat of the top card
      card('c'),
    ]),
  ];

  test('tracks of top and list in screen order, first repeat wins', () {
    expect([for (final c in playQueueCards(sections)) c.id], ['a', 'b', 'c']);
  });

  test('indexOfCard matches by id', () {
    final queue = playQueueCards(sections);
    expect(indexOfCard(queue, card('c')), 2);
    expect(indexOfCard(queue, card('nope')), -1);
  });
}
