import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/results/chip_cards.dart';
import '../../domain/results/result_kind.dart';
import '../../state/search/online_play.dart' show SearchListKey;
import '../../state/search/online_search_controller.dart' show SearchKey;
import '../../state/search/online_search_state.dart';
import '../rows/online_section.dart';
import '../search/paging_footer.dart';
import '../source/tab_play_bar.dart';
import '../states/first_page_states.dart';
import '../states/no_results_view.dart';
import '../states/online_failure_band.dart';
import 'card_list_slivers.dart';
import 'results_chips.dart' show resultKindTitle;

/// Grey rows or cards of a kind that loads: under those already seen, and on a
/// page that has none.
const _waitingMore = 3, _waitingFirst = 6;

/// "Tất cả": the source's top result, then one part per kind. A part's `›`
/// picks its chip ([onKind]). Nothing here pages.
List<Widget> overviewSlivers(
  BuildContext context,
  SearchResults results, {
  required SearchKey searchKey,
  required PlayCard onPlay,
  required ValueChanged<ResultKind> onKind,
}) {
  final l10n = AppLocalizations.of(context);
  final listKey = SearchListKey(searchKey);
  final overview = resultOverview(results.sections);
  List<Widget> section(
    PageSection section, {
    VoidCallback? onSeeAll,
    String? only,
  }) => onlineSectionSlivers(
    context,
    section,
    listKey: listKey,
    page: null,
    onPlay: onPlay,
    onSeeAll: onSeeAll,
    seeAllOnly: only,
  );
  return [
    // The app's own title, not the source's: it reads like the parts below.
    for (final top in overview.top)
      ...section(PageSection(layout: SectionLayout.top, cards: top.cards)),
    for (final MapEntry(key: kind, value: cards) in overview.parts.entries)
      ...() {
        final title = resultKindTitle(l10n, kind);
        final only = l10n.onlineSeeOnlyKind(title.toLowerCase());
        void pick() => onKind(kind);
        if (kind != ResultKind.songs) {
          return section(
            PageSection(
              title: title,
              layout: SectionLayout.shelf,
              cards: cards,
            ),
            onSeeAll: pick,
            only: only,
          );
        }
        // Its own title row: a short list of songs keeps the `›` too.
        return [
          sectionTitleSliver(
            title,
            libraryGutter(context),
            onSeeAll: pick,
            onlyLabel: only,
          ),
          ...section(PageSection(layout: SectionLayout.list, cards: cards)),
        ];
      }(),
  ];
}

/// One kind chip: [cards] (those already seen, then the filter's), and at the
/// end what the chip's search is doing. [view] is that search: the filtered
/// one, or the unfiltered answer when the source has no filter for [kind].
/// [autoPages] false: the next page waits for a scroll.
List<Widget> kindSlivers(
  BuildContext context,
  OnlineSearchView view, {
  required ResultKind kind,
  required List<OnlineCard> cards,
  required bool autoPages,
  required SearchKey searchKey,
  required String sourceName,
  required PlayCard onPlay,
  required VoidCallback onPlayAll,
  required VoidCallback onShuffle,
  required VoidCallback onRetry,
}) {
  final songs = kind == ResultKind.songs;
  final loading = view is SearchLoading;
  final waiting = cards.isEmpty ? _waitingFirst : _waitingMore;
  if (cards.isEmpty && !loading) {
    // An answer with cards of other kinds only is no result for this one.
    if (view is SearchResults) {
      return [
        fillSliver(
          context,
          NoResultsView(
            sourceName: sourceName,
            query: searchKey.query,
            withHint: false,
          ),
        ),
      ];
    }
    return firstPageSlivers(
      context,
      view,
      searchKey: searchKey,
      sourceName: sourceName,
      onRetry: onRetry,
      chipChosen: true,
    );
  }
  return [
    if (view is SearchResults && pagingBandOnTop(view))
      pagingBandSliver(
        context,
        view,
        searchKey: searchKey,
        sourceName: sourceName,
        onRetry: onRetry,
      ),
    // Kept while the first songs load, so the rows do not move down.
    if (songs && (cards.isNotEmpty || loading))
      SliverToBoxAdapter(
        child: TabPlayBar(
          count: cards.length,
          more: switch (view) {
            SearchEmpty() => false,
            SearchResults(:final next) => next != null,
            _ => true,
          },
          onPlay: cards.isEmpty ? null : onPlayAll,
          onShuffle: cards.isEmpty ? null : onShuffle,
        ),
      ),
    ...cardListSlivers(
      context,
      cards,
      grid: !songs,
      listKey: SearchListKey(searchKey),
      onPlay: onPlay,
      kind: kind,
      waiting: loading ? waiting : 0,
    ),
    ...switch (view) {
      SearchLoading() when songs => [
        SliverToBoxAdapter(child: _WaitingSongs(rows: waiting)),
      ],
      SearchFailed(:final failure, :final retryAt, :final span) => [
        SliverPadding(
          padding: const EdgeInsets.all(KSpace.x4),
          sliver: SliverToBoxAdapter(
            child: OnlineFailureBand(
              compact: true,
              failure: failure,
              retryAt: retryAt,
              span: span,
              installId: searchKey.installId,
              sourceName: sourceName,
              onRetry: onRetry,
            ),
          ),
        ),
      ],
      // While a next page waits for a scroll nothing is loading.
      SearchResults(:final paging) when autoPages || paging is! PagingIdle => [
        SliverToBoxAdapter(
          child: PagingFooter(
            results: view,
            searchKey: searchKey,
            sourceName: sourceName,
            onRetry: onRetry,
          ),
        ),
      ],
      _ => const <Widget>[],
    },
  ];
}

/// One of the source's own filters: its answer as it is, rows or a grid.
/// While it loads, a filter that declares its [kind] shows that kind's shape.
List<Widget> ownFilterSlivers(
  BuildContext context,
  OnlineSearchView view, {
  ResultKind? kind,
  required SearchKey searchKey,
  required String sourceName,
  required PlayCard onPlay,
  required VoidCallback onRetry,
}) {
  if (view is SearchLoading && kind != null) {
    // No play bar: the answer of an own filter has none.
    return kind == ResultKind.songs
        ? const [SliverToBoxAdapter(child: _WaitingSongs(rows: _waitingFirst))]
        : cardListSlivers(
            context,
            const [],
            grid: true,
            listKey: SearchListKey(searchKey),
            onPlay: onPlay,
            kind: kind,
            waiting: _waitingFirst,
          );
  }
  if (view is! SearchResults) {
    return firstPageSlivers(
      context,
      view,
      searchKey: searchKey,
      sourceName: sourceName,
      onRetry: onRetry,
      chipChosen: true,
    );
  }
  return [
    if (pagingBandOnTop(view))
      pagingBandSliver(
        context,
        view,
        searchKey: searchKey,
        sourceName: sourceName,
        onRetry: onRetry,
      ),
    ...cardListSlivers(
      context,
      view.sections.firstOrNull?.cards ?? const [],
      grid: view.grid,
      listKey: SearchListKey(searchKey),
      onPlay: onPlay,
    ),
    SliverToBoxAdapter(
      child: PagingFooter(
        results: view,
        searchKey: searchKey,
        sourceName: sourceName,
        onRetry: onRetry,
      ),
    ),
  ];
}

class _WaitingSongs extends StatelessWidget {
  const _WaitingSongs({required this.rows});

  final int rows;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: AppLocalizations.of(context).onlineLoading,
    child: ExcludeSemantics(
      child: KMediaCardSkeletonList(
        rowCount: rows,
        horizontalPadding: libraryRowGutter(context),
      ),
    ),
  );
}
