import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import 'online_search_state.dart';
import 'page_merge.dart';
import 'rate_limit_window.dart';

/// The view after the first page answered; null = abandoned, keep the state.
/// [now] fixes `retryAt` once, when the failure arrives.
OnlineSearchView? viewAfterFirst(
  OnlineResult<PageRead> result,
  DateTime now, {
  bool oneKind = false,
}) => switch (result) {
  OnlineAbandoned() => null,
  OnlineFailed(:final failure) => _failedFirst(failure, now),
  OnlineOk(:final value) => _firstView(value.page, oneKind),
};

OnlineSearchView _firstView(OnlinePage page, bool oneKind) {
  final first = firstResults(page, oneKind: oneKind);
  return first.sections.isEmpty ? const SearchEmpty() : first;
}

/// The view after a later page answered; null = abandoned.
OnlineSearchView? viewAfterNext(
  SearchResults current,
  OnlineResult<PageRead> result,
  DateTime now,
) => switch (result) {
  OnlineAbandoned() => null,
  OnlineFailed(:final failure) => current.withPaging(_failedNext(failure, now)),
  OnlineOk(:final value) => mergePage(current, value.page),
};

SearchFailed _failedFirst(OnlineFailure failure, DateTime now) {
  final at = retryAtOf(failure, now);
  return SearchFailed(failure, at, rateSpanOf(at, now));
}

PagingFailed _failedNext(OnlineFailure failure, DateTime now) {
  final at = retryAtOf(failure, now);
  return PagingFailed(failure, at, rateSpanOf(at, now));
}
