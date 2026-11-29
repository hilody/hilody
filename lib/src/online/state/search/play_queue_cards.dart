import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';

/// The playable cards of a results page in screen order: tracks of the `top`
/// and `list` sections (shelves are not part of the queue). A repeated id
/// counts once, the first wins.
List<OnlineCard> playQueueCards(List<PageSection> sections) {
  final seen = <String>{};
  return [
    for (final s in sections)
      if (s.layout != SectionLayout.shelf)
        for (final c in s.cards)
          if (c.kind == OnlineCardKind.track && seen.add(c.id)) c,
  ];
}

/// Where [card] stands in [queue] (matched by id), or -1.
int indexOfCard(List<OnlineCard> queue, OnlineCard card) =>
    queue.indexWhere((c) => c.id == card.id);
