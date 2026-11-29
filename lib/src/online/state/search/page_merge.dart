import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import 'online_search_state.dart';

const maxSearchPages = 50;
const maxSearchRows = 1000;

int _rows(Iterable<PageSection> sections) =>
    sections.fold(0, (n, s) => n + s.cards.length);

/// The state after the first page: empty sections dropped. The last `list`
/// section is the one later pages extend; with none, `next` is ignored.
SearchResults firstResults(OnlinePage page) {
  final sections = [
    for (final s in page.sections)
      if (s.cards.isNotEmpty) s,
  ];
  final paging = sections.lastIndexWhere((s) => s.layout == SectionLayout.list);
  final rows = _rows(sections);
  return SearchResults(
    sections: sections,
    pagingSection: paging < 0 ? null : paging,
    next: paging < 0 || rows >= maxSearchRows ? null : page.next,
    rowsLoaded: rows,
  );
}

(OnlineCardKind, String) _key(OnlineCard c) => (c.kind, c.id);

/// Appends the cards of [page]'s `top` and `list` sections to the paging
/// section of [current]; shelves are dropped. Cards already shown are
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
    );
  }
  final seen = <(OnlineCardKind, String)>{
    for (final s in current.sections)
      if (s.layout != SectionLayout.shelf)
        for (final c in s.cards) _key(c),
  };
  final added = <OnlineCard>[];
  for (final s in page.sections) {
    if (s.layout == SectionLayout.shelf) continue;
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
  );
}
