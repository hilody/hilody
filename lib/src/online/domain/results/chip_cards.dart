import '../contract/online_card.dart';
import '../contract/online_page.dart';
import 'result_kind.dart';

/// Songs listed on "Tất cả" before the `›`.
const overviewSongs = 5;

/// The cards of one kind chip: every card of [kind] in the unfiltered answer
/// ([seen]) in the order shown, then those only the filtered answer ([asked])
/// has. A card (kind, id) counts once, so what was on screen never moves.
List<OnlineCard> chipCards(
  ResultKind kind,
  Iterable<PageSection> seen, [
  Iterable<PageSection> asked = const [],
]) {
  final ids = <(OnlineCardKind, String)>{};
  return [
    for (final s in seen.followedBy(asked))
      for (final c in s.cards)
        if (resultKindOf(c.kind) == kind && ids.add((c.kind, c.id))) c,
  ];
}

/// What "Tất cả" shows: the source's top sections, then the other cards of
/// each kind. A card of a top section is not repeated below it, and songs are
/// cut to [overviewSongs]. A kind without cards has no entry.
({List<PageSection> top, Map<ResultKind, List<OnlineCard>> parts})
resultOverview(List<PageSection> sections) {
  final top = [
    for (final s in sections)
      if (s.layout == SectionLayout.top) s,
  ];
  final onTop = {
    for (final s in top)
      for (final c in s.cards) (c.kind, c.id),
  };
  final parts = <ResultKind, List<OnlineCard>>{};
  for (final kind in ResultKind.values) {
    var cards = chipCards(
      kind,
      sections,
    ).where((c) => !onTop.contains((c.kind, c.id)));
    if (kind == ResultKind.songs) cards = cards.take(overviewSongs);
    if (cards.isNotEmpty) parts[kind] = cards.toList();
  }
  return (top: top, parts: parts);
}
