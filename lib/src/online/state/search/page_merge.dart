import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import 'online_search_state.dart';

const maxSearchPages = 50;
const maxSearchRows = 1000;

int _rows(Iterable<PageSection> sections) =>
    sections.fold(0, (n, s) => n + s.cards.length);

/// The page's filters: empty input dropped (it would repeat the unfiltered
/// answer), order kept, at most [maxFilters].
List<PageFilter> _filtersOf(OnlinePage page) => [
  for (final f in page.filters)
    if (f.input.isNotEmpty) f,
].take(maxFilters).toList();

/// The state after the first page: empty sections dropped. The last `list`
/// section is the one later pages extend; with none, `next` is ignored. A
/// paging section that a filter shows in full (its `moreFilter` is a filter
/// input) is cut on screen, so it does not page.
///
/// With [oneKind] (the answer of one filter) every section, shelves too, is
/// flattened into one untitled list without repeated cards.
SearchResults firstResults(OnlinePage page, {bool oneKind = false}) {
  final filters = _filtersOf(page);
  final sections = [
    for (final s in page.sections)
      if (s.cards.isNotEmpty) s,
  ];
  if (oneKind) return _oneKindResults(sections, page, filters);
  final paging = sections.lastIndexWhere((s) => s.layout == SectionLayout.list);
  final rows = _rows(sections);
  final cut =
      paging >= 0 && filters.any((f) => f.input == sections[paging].moreFilter);
  return SearchResults(
    sections: sections,
    pagingSection: paging < 0 ? null : paging,
    next: paging < 0 || cut || rows >= maxSearchRows ? null : page.next,
    rowsLoaded: rows,
    filters: filters,
  );
}

SearchResults _oneKindResults(
  List<PageSection> sections,
  OnlinePage page,
  List<PageFilter> filters,
) {
  final seen = <(OnlineCardKind, String)>{};
  final cards = [
    for (final s in sections)
      for (final c in s.cards)
        if (seen.add(_key(c))) c,
  ];
  if (cards.isEmpty) {
    return SearchResults(sections: const [], rowsLoaded: 0, filters: filters);
  }
  return SearchResults(
    sections: [PageSection(layout: SectionLayout.list, cards: cards)],
    pagingSection: 0,
    next: cards.length >= maxSearchRows ? null : page.next,
    rowsLoaded: cards.length,
    filters: filters,
    oneKind: true,
    grid: cards.every((c) => c.kind != OnlineCardKind.track),
  );
}

(OnlineCardKind, String) _key(OnlineCard c) => (c.kind, c.id);

/// Appends the cards of [page]'s `top` and `list` sections to the paging
/// section of [current]; shelves are dropped, except in a one-kind answer,
/// which appends every section's cards. Cards already shown are
/// skipped. Paging stops (`next == null`) when the page added no row, after
/// [maxSearchPages] pages or at [maxSearchRows] rows, whatever token the
/// plugin sent.
SearchResults mergePage(SearchResults current, OnlinePage page) {
  final at = current.pagingSection;
  if (at == null) {
    return SearchResults(
      sections: current.sections,
      pagesLoaded: current.pagesLoaded,
      rowsLoaded: current.rowsLoaded,
      filters: current.filters,
    );
  }
  final seen = <(OnlineCardKind, String)>{
    for (final s in current.sections)
      if (current.oneKind || s.layout != SectionLayout.shelf)
        for (final c in s.cards) _key(c),
  };
  final added = <OnlineCard>[];
  for (final s in page.sections) {
    if (!current.oneKind && s.layout == SectionLayout.shelf) continue;
    for (final c in s.cards) {
      if (seen.add(_key(c))) added.add(c);
    }
  }
  final target = current.sections[at];
  final sections = [...current.sections];
  sections[at] = PageSection(
    title: target.title,
    layout: target.layout,
    cards: [...target.cards, ...added],
    moreFilter: target.moreFilter,
  );
  final pages = current.pagesLoaded + 1;
  final rows = current.rowsLoaded + added.length;
  final done =
      added.isEmpty || pages >= maxSearchPages || rows >= maxSearchRows;
  return SearchResults(
    sections: sections,
    pagingSection: at,
    next: done ? null : page.next,
    pagesLoaded: pages,
    rowsLoaded: rows,
    filters: current.filters,
    oneKind: current.oneKind,
    grid: current.grid,
  );
}
