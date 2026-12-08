import 'package:material_ui/material_ui.dart';

import '../../domain/contract/online_page.dart';
import '../../state/browse/browse_queue.dart';
import '../../state/browse/tab_state.dart';
import '../../state/search/online_play.dart' show OnlineListKey, OnlinePlayPage;
import '../rows/online_section.dart';
import '../see_all/section_opener.dart';
import 'lazy_section.dart';

/// Whether a sections tab has anything to draw: a section with cards, or a
/// lazy one (its cards are not known yet).
bool sectionsHaveContent(List<PageSection> sections) =>
    sections.any((s) => s.lazy != null || s.cards.isNotEmpty);

/// The slivers of a tab made of sections, in the plugin's order. A section
/// with no cards is dropped; a lazy one asks for its cards from layout
/// through [onNeeded] / [onGone] / [onRetry] (called with its index in
/// [sections]). With [skipLazy] a lazy section is not drawn, and the others
/// keep their index. [onSeeAll] (given the section's index and the section as
/// drawn) opens the page behind the `›` of a section that has one.
List<Widget> tabSectionSlivers(
  BuildContext context,
  TabLoaded tab,
  List<PageSection> sections, {
  required OnlineListKey listKey,
  required OnlinePlayPage? page,
  required PlayCard onPlay,
  required void Function(int section) onNeeded,
  required void Function(int section) onGone,
  required void Function(int section) onRetry,
  SectionOpen? onSeeAll,
  bool skipLazy = false,
}) {
  List<Widget> slivers(PageSection section, int i) => onlineSectionSlivers(
    context,
    section,
    listKey: listKey,
    page: page,
    onPlay: onPlay,
    maxListRows: browseListRows,
    onSeeAll: onSeeAll == null ? null : () => onSeeAll(i, section),
  );
  return [
    for (var i = 0; i < sections.length; i++)
      if (sections[i].lazy != null) ...[
        if (!skipLazy)
          LazySection(
            key: ValueKey('lazy-$i'),
            section: sections[i],
            state: tab.lazy[i],
            onNeeded: () => onNeeded(i),
            onGone: () => onGone(i),
            onRetry: () => onRetry(i),
            loaded: (cards) => slivers(
              PageSection(
                title: sections[i].title,
                layout: sections[i].layout,
                cards: cards,
                ranked: sections[i].ranked,
                moreCall: sections[i].moreCall,
              ),
              i,
            ),
          ),
      ] else if (sections[i].cards.isNotEmpty)
        ...slivers(sections[i], i),
  ];
}
