import 'package:material_ui/material_ui.dart';

import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../state/search/online_play.dart' show SearchListKey;
import '../../state/search/online_search_controller.dart' show SearchKey;
import '../../state/search/online_search_state.dart';
import '../rows/online_section.dart';
import '../states/first_page_states.dart';
import 'one_kind_slivers.dart';
import 'paging_footer.dart';

/// Rows of a list that has its own chip, before the `›`.
const _cutRows = 5;

int? _cutBy(PageSection s, Set<String> chips) =>
    s.layout == SectionLayout.list && chips.contains(s.moreFilter)
    ? _cutRows
    : null;

/// The sections as the page shows them: a list cut for its chip keeps only
/// the rows on screen, so the play queue never runs into hidden rows.
List<PageSection> searchShownSections(
  List<PageSection> sections,
  Set<String> chipInputs,
) => [
  for (final s in sections)
    if (_cutBy(s, chipInputs) case final cut?)
      PageSection(
        title: s.title,
        layout: s.layout,
        cards: s.cards.take(cut).toList(),
        moreFilter: s.moreFilter,
        ranked: s.ranked,
      )
    else
      s,
];

/// The slivers of loaded results: the rate-limit strip, the rows (one-kind
/// view or the plugin's sections) and the paging footer. A list that has its
/// own chip shows 5 rows and a `›` that picks that chip.
List<Widget> resultsSlivers(
  BuildContext context,
  SearchResults results, {
  required SearchKey searchKey,
  required String sourceName,
  required Set<String> chipInputs,
  required ValueChanged<String?>? onChip,
  required PlayCard onPlay,
  required VoidCallback onRetry,
  void Function(OnlineCard card)? onRadio,
}) {
  final listKey = SearchListKey(searchKey);
  return [
    if (pagingBandOnTop(results))
      pagingBandSliver(
        context,
        results,
        searchKey: searchKey,
        sourceName: sourceName,
        onRetry: onRetry,
      ),
    if (results.oneKind)
      ...oneKindSlivers(context, results, listKey: listKey, onPlay: onPlay)
    else
      for (final section in results.sections)
        ...onlineSectionSlivers(
          context,
          section,
          listKey: listKey,
          onPlay: onPlay,
          onRadio: onRadio,
          maxListRows: _cutBy(section, chipInputs),
          onSeeAll: switch (section.moreFilter) {
            final input? when onChip != null && chipInputs.contains(input) =>
              () => onChip(input),
            _ => null,
          },
        ),
    SliverToBoxAdapter(
      child: PagingFooter(
        results: results,
        searchKey: searchKey,
        sourceName: sourceName,
        onRetry: onRetry,
      ),
    ),
  ];
}
