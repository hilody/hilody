import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import 'online_search_state.dart';
import 'page_merge.dart';
import 'rate_limit_window.dart';

/// The view after the first page answered; null = abandoned, keep the state.
/// [now] fixes `retryAt` once, when the failure arrives.
OnlineSearchView? viewAfterFirst(OnlineResult<PageRead> result, DateTime now) =>
    switch (result) {
      OnlineAbandoned() => null,
      OnlineFailed(:final failure) => SearchFailed(
        failure,
        retryAtOf(failure, now),
      ),
      OnlineOk(:final value) => _firstView(value.page),
    };

OnlineSearchView _firstView(OnlinePage page) {
  final first = firstResults(page);
  return first.sections.isEmpty ? const SearchEmpty() : first;
}

/// The view after a later page answered; null = abandoned.
OnlineSearchView? viewAfterNext(
  SearchResults current,
  OnlineResult<PageRead> result,
  DateTime now,
) => switch (result) {
  OnlineAbandoned() => null,
  OnlineFailed(:final failure) => current.withPaging(
    PagingFailed(failure, retryAtOf(failure, now)),
  ),
  OnlineOk(:final value) => mergePage(current, value.page),
};
