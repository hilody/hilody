import '../../domain/failure/online_failure.dart';
import '../browse/tab_state.dart';

/// What a paged page (one script, one input) shows.
sealed class PagedPageState {
  const PagedPageState();
}

/// Waiting for the scripts, the settings or the first answer.
final class PagedPageLoading extends PagedPageState {
  const PagedPageLoading();
}

/// A required setting is empty: nothing ran.
final class PagedPageNeedsConfig extends PagedPageState {
  const PagedPageNeedsConfig(this.fieldTitles);

  final List<String> fieldTitles;
}

/// The first page failed. [retryAt] and [span] are fixed when it arrived.
/// [retryable] is false when nothing on the page can fix it (a script the
/// install does not declare): the page shows no Thử lại.
final class PagedPageFailed extends PagedPageState {
  const PagedPageFailed(this.failure, [this.retryAt, this.span])
    : retryable = true;

  /// The install does not declare the script: no run, no Thử lại.
  const PagedPageFailed.noScript()
    : failure = const OnlineFailure(OnlineFailureKind.noScript),
      retryAt = null,
      span = null,
      retryable = false;

  final OnlineFailure failure;
  final DateTime? retryAt;
  final Duration? span;
  final bool retryable;
}

/// The first page was read: [tab] is a flat list (one `list` answer, paged)
/// or sections (not paged), see `pagedTabFromPage`.
final class PagedPageLoaded extends PagedPageState {
  const PagedPageLoaded(this.tab);

  final TabLoaded tab;
}
