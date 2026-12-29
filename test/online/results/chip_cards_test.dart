import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/results/chip_cards.dart';
import 'package:hilody/src/online/domain/results/result_kind.dart';

OnlineCard _card(String id, [OnlineCardKind kind = OnlineCardKind.playlist]) =>
    OnlineCard(kind: kind, id: id, title: 'Blinding Lights');

PageSection _section(
  Iterable<OnlineCard> cards, [
  SectionLayout layout = SectionLayout.shelf,
]) => PageSection(layout: layout, cards: cards.toList());

List<String> _ids(Iterable<OnlineCard> cards) => [for (final c in cards) c.id];

void main() {
  test('seen cards stay first in their order, new ones under them', () {
    final seen = [
      _section([_card('b'), _card('x', OnlineCardKind.album), _card('a')]),
      _section([_card('c'), _card('b')]),
    ];
    final asked = [
      _section([_card('d'), _card('a'), _card('c'), _card('e')]),
    ];
    expect(_ids(chipCards(ResultKind.playlists, seen)), ['b', 'a', 'c']);
    expect(_ids(chipCards(ResultKind.playlists, seen, asked)), [
      'b',
      'a',
      'c',
      'd',
      'e',
    ]);
  });

  test('ids are unique per kind, not across kinds', () {
    final both = [
      _section([_card('1', OnlineCardKind.track), _card('1')]),
    ];
    expect(chipCards(ResultKind.songs, both), hasLength(1));
    expect(chipCards(ResultKind.playlists, both), hasLength(1));
  });

  test('the overview groups by kind, cuts songs and repeats no top card', () {
    OnlineCard song(String id) => _card(id, OnlineCardKind.track);
    final overview = resultOverview([
      _section([song('s0')], SectionLayout.top),
      _section([_card('p')]),
      _section([for (var i = 0; i < 9; i++) song('s$i')], SectionLayout.list),
    ]);
    expect(overview.top.single.cards.single.id, 's0');
    expect(overview.parts.keys, [ResultKind.songs, ResultKind.playlists]);
    expect(_ids(overview.parts[ResultKind.songs]!), [
      's1',
      's2',
      's3',
      's4',
      's5',
    ]);
  });
}
