import '../contract/online_card.dart';

/// Most cards one paged list loads.
const maxPagedRows = 1000;

/// Most pages one paged list loads.
const maxPagedPages = 50;

/// The cards of a paged list after a page was added, and what paging does
/// next.
class CardPageMerge {
  const CardPageMerge({
    required this.cards,
    required this.next,
    required this.capped,
    required this.pages,
    required this.seenNext,
  });

  /// Every loaded card; a repeated card keeps its first place.
  final List<OnlineCard> cards;

  /// Token of the next page; null when paging is over, for any reason.
  final String? next;

  /// The plugin offered a next page but paging stopped by a rule (a cap, a
  /// token seen before, a page with nothing new). The list is cut short.
  final bool capped;

  /// Pages loaded so far.
  final int pages;

  /// Every `next` token followed so far, the one in [next] included.
  final Set<String> seenNext;
}

(OnlineCardKind, String) _identity(OnlineCard c) => (c.kind, c.id);

/// Adds the cards of one page ([page], its token [pageNext]) to [loaded]
/// ([pages] pages so far, [seenNext] the tokens already followed).
///
/// Paging stops, clearing `next`, when the page added no new card, its token
/// was followed before, [maxPagedPages] pages are loaded or [maxPagedRows]
/// cards are held, whatever token the plugin sends. A repeated card is
/// dropped, the first one wins. Pure: no state, no I/O.
CardPageMerge mergeCardPage({
  required List<OnlineCard> loaded,
  required Set<String> seenNext,
  required int pages,
  required List<OnlineCard> page,
  required String? pageNext,
}) {
  final seen = {for (final c in loaded) _identity(c)};
  final added = [
    for (final c in page)
      if (seen.add(_identity(c))) c,
  ];
  final cards = added.isEmpty ? loaded : [...loaded, ...added];
  final count = pages + 1;
  final stop =
      pageNext == null ||
      added.isEmpty ||
      seenNext.contains(pageNext) ||
      count >= maxPagedPages ||
      cards.length >= maxPagedRows;
  return CardPageMerge(
    cards: cards,
    next: stop ? null : pageNext,
    capped: stop && pageNext != null,
    pages: count,
    seenNext: {...seenNext, ?pageNext},
  );
}

/// The first page of a paged list: [mergeCardPage] onto nothing, counted as
/// page one. A first page with no card ends paging.
CardPageMerge firstCardPage(List<OnlineCard> page, String? pageNext) {
  final seen = <(OnlineCardKind, String)>{};
  final cards = [
    for (final c in page)
      if (seen.add(_identity(c))) c,
  ];
  final stop =
      pageNext == null || cards.isEmpty || cards.length >= maxPagedRows;
  return CardPageMerge(
    cards: cards,
    next: stop ? null : pageNext,
    capped: stop && pageNext != null,
    pages: 1,
    seenNext: {?pageNext},
  );
}
