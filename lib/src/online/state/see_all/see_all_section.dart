import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../browse/browse_queue.dart' show browseListRows;
import '../browse/source_page_state.dart';
import '../browse/tab_state.dart';
import '../detail/detail_state.dart';
import '../genre/genre_page_state.dart';

/// The loaded cards of one titled `list` section that a page cut to
/// [browseListRows] rows. A record, so two lookups of an unchanged section
/// are equal ([cards] is the owner's own list, compared by identity) and a
/// `select` on it does not rebuild.
typedef SeeAllSection = ({String title, bool ranked, List<OnlineCard> cards});

SeeAllSection? _cut(
  String? title,
  SectionLayout layout,
  bool ranked,
  List<OnlineCard> cards,
) {
  if (title == null ||
      layout != SectionLayout.list ||
      cards.length <= browseListRows) {
    return null;
  }
  return (title: title, ranked: ranked, cards: cards);
}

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
  if (s.lazy == null) return _cut(s.title, s.layout, s.ranked, s.cards);
  final lazy = loaded.lazy[section];
  return lazy is LazyLoaded
      ? _cut(s.title, s.layout, s.ranked, lazy.cards)
      : null;
}

/// Section [section] of a loaded artist page.
SeeAllSection? artistSeeAllSection(DetailState state, int section) {
  if (state is! DetailLoaded || section >= state.sections.length) return null;
  final s = state.sections[section];
  return _cut(s.title, s.layout, s.ranked, s.cards);
}

/// Section [section] of a loaded genre page that answered with sections.
/// A flat answer has no cut section.
SeeAllSection? genreSeeAllSection(GenrePageState state, int section) {
  if (state is! GenrePageLoaded) return null;
  final content = state.tab.content;
  if (content is! TabSections || section >= content.sections.length) {
    return null;
  }
  final s = content.sections[section];
  return _cut(s.title, s.layout, s.ranked, s.cards);
}
