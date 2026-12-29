import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/results/result_kind.dart';

/// What a search results page shows.
sealed class OnlineSearchView {
  const OnlineSearchView();
}

final class SearchLoading extends OnlineSearchView {
  const SearchLoading();
}

/// The source answered but has nothing for the query.
final class SearchEmpty extends OnlineSearchView {
  const SearchEmpty();
}

/// The first page failed. [retryAt] and [span] are decided once, when the
/// failure arrived (see `retryAtOf`, `rateSpanOf`); null = no known end.
final class SearchFailed extends OnlineSearchView {
  const SearchFailed(this.failure, [this.retryAt, this.span]);

  final OnlineFailure failure;
  final DateTime? retryAt;

  /// Length of the pause when it began.
  final Duration? span;
}

/// State of the page below the last row.
sealed class PagingState {
  const PagingState();
}

final class PagingIdle extends PagingState {
  const PagingIdle();
}

final class PagingLoading extends PagingState {
  const PagingLoading();
}

final class PagingFailed extends PagingState {
  const PagingFailed(this.failure, [this.retryAt, this.span]);

  final OnlineFailure failure;
  final DateTime? retryAt;
  final Duration? span;
}

final class SearchResults extends OnlineSearchView {
  const SearchResults({
    required this.sections,
    this.pagingSection,
    this.next,
    this.pagesLoaded = 1,
    required this.rowsLoaded,
    this.paging = const PagingIdle(),
    this.filters = const [],
    this.kindFilters = const {},
    this.oneKind = false,
    this.grid = false,
  });

  /// Sections after merging every loaded page, in the plugin's order.
  final List<PageSection> sections;

  /// Index in [sections] of the list that later pages extend, or null.
  final int? pagingSection;

  /// Token of the next page; null = nothing more to load.
  final String? next;
  final int pagesLoaded;
  final int rowsLoaded;
  final PagingState paging;

  /// The plugin's filters from the first page (empty input dropped).
  final List<PageFilter> filters;

  /// The filter of each kind, from the first page of an unfiltered answer.
  final Map<ResultKind, String> kindFilters;

  /// Answer of one filter: every section flattened into one untitled list.
  final bool oneKind;

  /// A one-kind answer drawn as a card grid; fixed by its first page so a
  /// later page with a track never flips the layout.
  final bool grid;

  SearchResults withPaging(PagingState paging) => SearchResults(
    sections: sections,
    pagingSection: pagingSection,
    next: next,
    pagesLoaded: pagesLoaded,
    rowsLoaded: rowsLoaded,
    paging: paging,
    filters: filters,
    kindFilters: kindFilters,
    oneKind: oneKind,
    grid: grid,
  );
}
