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

/// The first page of a tab of sections: a section with nothing to draw is
/// dropped. It pages like a flat list, unless [ignoreNext].
TabLoaded firstSections(OnlinePage page, {bool ignoreNext = false}) {
  final sections = _drawn(page);
  final rows = _rows(sections);
  final next = ignoreNext || sections.isEmpty ? null : page.next;
  return TabLoaded(
    content: TabSections(sections),
    next: rows >= maxFlatRows ? null : next,
    rowsLoaded: rows,
    seenNext: {?next},
  );
}

List<PageSection> _drawn(OnlinePage page) => [
  for (final s in page.sections)
    if (s.cards.isNotEmpty || s.lazy != null) s,
];

int _rows(List<PageSection> sections) =>
    sections.fold(0, (n, s) => n + s.cards.length);

/// Appends a later [page] to the sections of [loaded], so a section keeps its
/// index (lazy states are by index). The page's first list carries on the last
/// one when it has the same title or none; a repeated card is dropped there.
/// A page with no section keeps paging (the next scroll asks again); one that
/// only repeats cards stops it. The limits are those of [mergeFlat].
TabLoaded mergeSections(TabLoaded loaded, OnlinePage page) {
  final content = loaded.content;
  if (content is! TabSections) return loaded.copyWith(clearNext: true);
  final sections = [...content.sections];
  final added = _drawn(page);
  var grew = false;
  if (added.isNotEmpty && sections.isNotEmpty) {
    final last = sections.last;
    final head = added.first;
    if ((head.title == null || head.title == last.title) &&
        _plainList(last) &&
        _plainList(head)) {
      final seen = {for (final c in last.cards) _identity(c)};
      final cards = [
        for (final c in head.cards)
          if (seen.add(_identity(c))) c,
      ];
      grew = cards.isNotEmpty;
      sections.last = PageSection(
        title: last.title,
        layout: last.layout,
        cards: [...last.cards, ...cards],
        ranked: last.ranked,
        moreCall: last.moreCall,
      );
      added.removeAt(0);
      if (added.isEmpty && !grew) return _paged(loaded, page, stop: true);
    }
  }
  sections.addAll(added);
  return _paged(
    loaded.copyWith(content: TabSections(sections)),
    page,
    rows: _rows(sections),
  );
}

bool _plainList(PageSection s) =>
    s.layout == SectionLayout.list && s.lazy == null;

/// [loaded] after one more [page]: its token, page and row counts.
TabLoaded _paged(
  TabLoaded loaded,
  OnlinePage page, {
  int? rows,
  bool stop = false,
}) {
  final next = page.next;
  final pages = loaded.pagesLoaded + 1;
  final total = rows ?? loaded.rowsLoaded;
  final done =
      stop ||
      next == null ||
      loaded.seenNext.contains(next) ||
      pages >= maxFlatPages ||
      total >= maxFlatRows;
  return loaded.copyWith(
    next: next,
    clearNext: done,
    pagesLoaded: pages,
    rowsLoaded: total,
    seenNext: {...loaded.seenNext, ?next},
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
  return _paged(
    loaded.copyWith(
      content: TabFlat([...content.cards, ...added], ranked: content.ranked),
    ),
    page,
    rows: loaded.rowsLoaded + added.length,
    stop: added.isEmpty,
  );
}
