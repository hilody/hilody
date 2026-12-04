import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import 'tab_state.dart';

/// How many cards of a `list` section the page shows.
const browseListRows = 5;

/// The playable cards a tab shows, in screen order: tracks of the `top`
/// section, the first [browseListRows] of each `list` section (a lazy one
/// once loaded) or the whole loaded flat list. Shelves are not part of the
/// queue. A repeated id counts once, the first wins.
List<OnlineCard> browseQueueCards(TabLoaded tab) {
  final seen = <String>{};
  Iterable<OnlineCard> shown() sync* {
    switch (tab.content) {
      case TabFlat(:final cards):
        yield* cards;
      case TabSections(:final sections):
        for (var i = 0; i < sections.length; i++) {
          final s = sections[i];
          final loaded = tab.lazy[i];
          final cards = s.lazy == null
              ? s.cards
              : loaded is LazyLoaded
              ? loaded.cards
              : const <OnlineCard>[];
          switch (s.layout) {
            case SectionLayout.top:
              yield* cards;
            case SectionLayout.list:
              yield* cards.take(browseListRows);
            case SectionLayout.shelf:
              break;
          }
        }
    }
  }

  return [
    for (final c in shown())
      if (c.kind == OnlineCardKind.track && seen.add(c.id)) c,
  ];
}
