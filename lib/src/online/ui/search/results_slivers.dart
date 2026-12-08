import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/contract/online_card.dart' show OnlineCardKind;
import '../../domain/contract/online_page.dart';
import '../../state/search/online_play.dart' show SearchListKey;
import '../../state/search/online_search_controller.dart' show SearchKey;
import '../../state/search/online_search_state.dart';
import '../../state/see_all/see_all_ref.dart' show SearchSeeAll;
import '../../state/see_all/see_all_section.dart' show sectionHasSeeAll;
import '../rows/online_section.dart';
import '../states/first_page_states.dart';
import 'one_kind_slivers.dart';
import 'online_locations.dart';
import 'paging_footer.dart';

/// Rows of a list that has its own chip, before the `›`.
const _cutRows = 5;

int? _cutBy(PageSection s, Set<String> chips) =>
    s.layout == SectionLayout.list && chips.contains(s.moreFilter)
    ? _cutRows
    : null;

/// Name of the `›` that picks a chip: "Chỉ bài hát" for a section of songs,
/// else "Chỉ `<chip title in lower case>`". Null for a `›` that opens a page.
String? _onlyLabel(
  BuildContext context,
  PageSection section,
  Set<String> chipInputs,
  Map<String, String> chipTitles,
  ValueChanged<String?>? onChip,
) {
  final input = section.moreFilter;
  if (onChip == null || input == null || !chipInputs.contains(input)) {
    return null;
  }
  final l10n = AppLocalizations.of(context);
  if (section.cards.isNotEmpty &&
      section.cards.every((c) => c.kind == OnlineCardKind.track)) {
    return l10n.onlineSeeOnlySongs;
  }
  final title = chipTitles[input]?.trim();
  if (title == null || title.isEmpty) return null;
  return l10n.onlineSeeOnlyKind(title.toLowerCase());
}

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
/// own chip shows 5 rows and a `›` that picks that chip; a titled shelf
/// without a chip opens its loaded cards.
List<Widget> resultsSlivers(
  BuildContext context,
  SearchResults results, {
  required SearchKey searchKey,
  required String sourceName,
  required Set<String> chipInputs,
  required Map<String, String> chipTitles,
  required ValueChanged<String?>? onChip,
  required PlayCard onPlay,
  required VoidCallback onRetry,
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
      for (final (index, section) in results.sections.indexed)
        ...onlineSectionSlivers(
          context,
          section,
          listKey: listKey,
          page: null,
          onPlay: onPlay,
          maxListRows: _cutBy(section, chipInputs),
          seeAllOnly: _onlyLabel(
            context,
            section,
            chipInputs,
            chipTitles,
            onChip,
          ),
          onSeeAll: switch (section.moreFilter) {
            final input? when onChip != null && chipInputs.contains(input) =>
              () => onChip(input),
            _
                when sectionHasSeeAll(
                  layout: section.layout,
                  title: section.title,
                  cards: section.cards.length,
                ) =>
              () => context.push<void>(
                OnlineLocations.seeAll(
                  searchKey.installId,
                  SearchSeeAll(searchKey.query, index),
                ),
              ),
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
