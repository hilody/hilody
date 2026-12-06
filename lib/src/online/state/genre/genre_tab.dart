import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import '../browse/flat_merge.dart';
import '../browse/paged_runs.dart' show PagedLoad;
import '../browse/tab_results.dart';
import '../browse/tab_state.dart';
import '../search/online_search_state.dart' show PagingIdle;
import '../search/rate_limit_window.dart';
import 'genre_page_state.dart';

/// The tab a genre's first answer turns into.
///
/// An answer whose only content is one `list` section (titled or not, with
/// or without `next`) is a flat list: every row, paged like a flat tab, the
/// section's own title dropped. A plain `items` answer is flat as well.
/// Anything else (two sections or more, a shelf, a `top`) keeps its sections
/// and is not paged. Empty and lazy sections never count: nothing loads
/// their cards on this page.
TabLoaded genreTabFromPage(OnlinePage page) {
  if (page.flat) return tabFromPage(page);
  final left = [
    for (final s in page.sections)
      if (s.lazy == null && s.cards.isNotEmpty) s,
  ];
  if (left.length == 1 && left.single.layout == SectionLayout.list) {
    return firstFlat(OnlinePage(sections: left, next: page.next, flat: true));
  }
  return TabLoaded(
    content: TabSections(left),
    rowsLoaded: left.fold(0, (n, s) => n + s.cards.length),
  );
}

/// What an answer of [kind] turns [current] into. An abandoned first page
/// would hang the page, so it shows as a failure; an abandoned later page
/// only ends its loading.
GenrePageState genrePageApply(
  GenrePageState current,
  PagedLoad kind,
  OnlineResult<PageRead> result,
  DateTime now,
) {
  if (kind == PagedLoad.first) {
    return genrePageAfterFirst(result, now) ??
        const GenrePageFailed(OnlineFailure(OnlineFailureKind.internal));
  }
  if (current is! GenrePageLoaded) return current;
  return genrePageAfterNext(current, result, now) ??
      GenrePageLoaded(current.tab.copyWith(paging: const PagingIdle()));
}

/// What the first answer turned into; null = abandoned.
GenrePageState? genrePageAfterFirst(
  OnlineResult<PageRead> result,
  DateTime now,
) => switch (result) {
  OnlineAbandoned() => null,
  OnlineFailed(:final failure) => _failed(failure, now),
  OnlineOk(:final value) => GenrePageLoaded(genreTabFromPage(value.page)),
};

/// A later page added to [loaded]; null = abandoned.
GenrePageLoaded? genrePageAfterNext(
  GenrePageLoaded loaded,
  OnlineResult<PageRead> result,
  DateTime now,
) {
  final tab = tabAfterNext(loaded.tab, result, now);
  return tab == null ? null : GenrePageLoaded(tab);
}

GenrePageFailed _failed(OnlineFailure failure, DateTime now) {
  final at = retryAtOf(failure, now);
  return GenrePageFailed(failure, at, rateSpanOf(at, now));
}

/// Nothing to draw: a flat list with no row and no page left, or no section
/// with content (a lazy or empty one never counts, see [genreTabFromPage]).
bool genreTabIsEmpty(TabLoaded tab) => switch (tab.content) {
  TabFlat(:final cards) => cards.isEmpty && tab.next == null,
  TabSections(:final sections) => sections.isEmpty,
};
