import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../browse/browse_queue.dart' show browseListRows;
import '../browse/source_page_state.dart';
import '../browse/tab_state.dart';
import '../detail/detail_state.dart';
import '../paged/paged_page_state.dart';
import '../search/online_search_state.dart';

/// The loaded cards of one titled section that has a Xem tất cả page. A
/// record, so two lookups of an unchanged section are equal ([cards] is the
/// owner's own list, compared by identity) and a `select` on it does not
/// rebuild.
typedef SeeAllSection = ({String title, bool ranked, List<OnlineCard> cards});

/// Whether a section has a Xem tất cả page (and so a `›`): it is titled and
/// is a `shelf`, or has a plugin `more` script ([more]), or is a `list` that
/// the page cut to [maxListRows] (null: the page cuts none). A `top` section
/// never has one. The `›` of the owner page and the lookup of the page it
/// opens both use this, so a `›` always resolves.
bool sectionHasSeeAll({
  required SectionLayout layout,
  required String? title,
  required int cards,
  int? maxListRows,
  bool more = false,
}) =>
    title != null &&
    switch (layout) {
      SectionLayout.top => false,
      SectionLayout.shelf => true,
      SectionLayout.list =>
        more || (maxListRows != null && cards > maxListRows),
    };

SeeAllSection? _resolve(
  PageSection s,
  List<OnlineCard> cards,
  int? maxListRows,
) =>
    sectionHasSeeAll(
      layout: s.layout,
      title: s.title,
      cards: cards.length,
      maxListRows: maxListRows,
      more: s.moreCall != null,
    )
    ? (title: s.title!, ranked: s.ranked, cards: cards)
    : null;

/// Section [section] of tab [tab] of a source page, a lazy one with the cards
/// it loaded. Null while anything is missing or the section is not one the
/// page cut.
SeeAllSection? tabSeeAllSection(SourcePageState state, int tab, int section) {
  if (state is! SourcePageReady || tab >= state.tabs.length) return null;
  final loaded = state.tabs[tab].state;
  if (loaded is! TabLoaded) return null;
  final content = loaded.content;
  if (content is! TabSections || section >= content.sections.length) {
    return null;
  }
  final s = content.sections[section];
  if (s.lazy == null) return _resolve(s, s.cards, browseListRows);
  final lazy = loaded.lazy[section];
  return lazy is LazyLoaded ? _resolve(s, lazy.cards, browseListRows) : null;
}

/// Whether a later page of tab [tab] can still add cards to [section]: only
/// the last section of a tab that has a next page.
bool tabSectionMayGrow(SourcePageState state, int tab, int section) {
  if (state is! SourcePageReady || tab >= state.tabs.length) return false;
  final loaded = state.tabs[tab].state;
  if (loaded is! TabLoaded || loaded.next == null) return false;
  final content = loaded.content;
  return content is TabSections && section == content.sections.length - 1;
}

/// Section [section] of a loaded album, playlist or artist page. An artist
/// page cuts its lists ([cutLists]); the others do not.
SeeAllSection? detailSeeAllSection(
  DetailState state,
  int section, {
  required bool cutLists,
}) {
  if (state is! DetailLoaded || section >= state.sections.length) return null;
  final s = state.sections[section];
  return _resolve(s, s.cards, cutLists ? browseListRows : null);
}

/// Section [section] of a loaded genre page that answered with sections.
/// A flat answer has no section.
SeeAllSection? pagedSeeAllSection(PagedPageState state, int section) {
  if (state is! PagedPageLoaded) return null;
  final content = state.tab.content;
  if (content is! TabSections || section >= content.sections.length) {
    return null;
  }
  final s = content.sections[section];
  return _resolve(s, s.cards, browseListRows);
}

/// Section [section] of the loaded, unfiltered results of a search, indexed
/// as the results page shows them. Only a titled shelf has a page: a list is
/// cut for its chip, never for a loaded-cards page, and a one-kind answer has
/// no sections.
SeeAllSection? searchSeeAllSection(OnlineSearchView state, int section) {
  if (state is! SearchResults ||
      state.oneKind ||
      section >= state.sections.length) {
    return null;
  }
  final s = state.sections[section];
  return _resolve(s, s.cards, null);
}
