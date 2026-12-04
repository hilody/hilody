import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import 'tab_state.dart';

const maxFlatPages = 50;
const maxFlatRows = 1000;

(OnlineCardKind, String) _identity(OnlineCard c) => (c.kind, c.id);

/// The cards of the one list of a flat [page]; empty for no list.
List<OnlineCard> _flatCards(OnlinePage page) =>
    page.sections.isEmpty ? const [] : page.sections.first.cards;

/// The first page of a flat tab: repeated cards dropped, `next` kept unless
/// the row cap is already reached.
TabLoaded firstFlat(OnlinePage page) {
  final seen = <(OnlineCardKind, String)>{};
  final cards = [
    for (final c in _flatCards(page))
      if (seen.add(_identity(c))) c,
  ];
  final ranked = page.sections.isNotEmpty && page.sections.first.ranked;
  final next = page.next;
  return TabLoaded(
    content: TabFlat(cards, ranked: ranked),
    next: cards.isEmpty || cards.length >= maxFlatRows ? null : next,
    rowsLoaded: cards.length,
    seenNext: {?next},
  );
}

/// Appends a later [page] to [loaded]. Paging stops (`next == null`) when
/// the page added no card, its `next` was already followed, after
/// [maxFlatPages] pages or at [maxFlatRows] rows, whatever token the plugin
/// sent.
TabLoaded mergeFlat(TabLoaded loaded, OnlinePage page) {
  final content = loaded.content;
  if (content is! TabFlat) return loaded.copyWith(clearNext: true);
  final seen = {for (final c in content.cards) _identity(c)};
  final added = [
    for (final c in _flatCards(page))
      if (seen.add(_identity(c))) c,
  ];
  final next = page.next;
  final pages = loaded.pagesLoaded + 1;
  final rows = loaded.rowsLoaded + added.length;
  final done =
      added.isEmpty ||
      next == null ||
      loaded.seenNext.contains(next) ||
      pages >= maxFlatPages ||
      rows >= maxFlatRows;
  return loaded.copyWith(
    content: TabFlat([...content.cards, ...added], ranked: content.ranked),
    next: next,
    clearNext: done,
    pagesLoaded: pages,
    rowsLoaded: rows,
    seenNext: {...loaded.seenNext, ?next},
  );
}
