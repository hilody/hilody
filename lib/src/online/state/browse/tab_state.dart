import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import '../search/online_search_state.dart' show PagingIdle, PagingState;

/// What a loaded tab shows: sections as the plugin gave them, or one flat
/// list (a plain `items` answer, extended by later pages).
sealed class TabContent {
  const TabContent();
}

final class TabSections extends TabContent {
  const TabSections(this.sections);

  final List<PageSection> sections;
}

final class TabFlat extends TabContent {
  const TabFlat(this.cards, {this.ranked = false});

  final List<OnlineCard> cards;

  /// The plugin ranked the list: rows carry their position.
  final bool ranked;
}

/// A lazy section (a section whose cards load on their own) the page asked
/// for. A section the page never asked for has no entry.
sealed class LazyState {
  const LazyState();
}

/// Waiting for its turn or running.
final class LazyLoading extends LazyState {
  const LazyLoading();
}

final class LazyLoaded extends LazyState {
  const LazyLoaded(this.cards);

  final List<OnlineCard> cards;
}

final class LazyFailed extends LazyState {
  const LazyFailed(this.failure, [this.retryAt, this.span]);

  final OnlineFailure failure;
  final DateTime? retryAt;
  final Duration? span;
}

sealed class TabState {
  const TabState();
}

/// Not asked for yet (or taken back to wait for its turn).
final class TabIdle extends TabState {
  const TabIdle();
}

final class TabLoading extends TabState {
  const TabLoading();
}

/// The first load failed. [retryAt] and [span] are fixed when it arrived.
final class TabFailed extends TabState {
  const TabFailed(this.failure, [this.retryAt, this.span]);

  final OnlineFailure failure;
  final DateTime? retryAt;
  final Duration? span;
}

final class TabLoaded extends TabState {
  const TabLoaded({
    required this.content,
    this.next,
    this.pagesLoaded = 1,
    required this.rowsLoaded,
    this.seenNext = const {},
    this.paging = const PagingIdle(),
    this.refreshing = false,
    this.refreshFailure,
    this.refreshRetryAt,
    this.refreshSpan,
    this.lazy = const {},
  });

  final TabContent content;

  /// Token of the next page of a flat list; null = nothing more.
  final String? next;
  final int pagesLoaded;
  final int rowsLoaded;

  /// Every `next` token already followed, to stop a plugin that loops.
  final Set<String> seenNext;
  final PagingState paging;

  /// A reload is running; the content stays on screen.
  final bool refreshing;

  /// The last reload failed; the content stays.
  final OnlineFailure? refreshFailure;

  /// When that failure's rate limit ends, fixed when it arrived.
  final DateTime? refreshRetryAt;
  final Duration? refreshSpan;

  /// Section index to the state of its lazy load.
  final Map<int, LazyState> lazy;

  TabLoaded copyWith({
    TabContent? content,
    String? next,
    bool clearNext = false,
    int? pagesLoaded,
    int? rowsLoaded,
    Set<String>? seenNext,
    PagingState? paging,
    bool? refreshing,
    OnlineFailure? refreshFailure,
    DateTime? refreshRetryAt,
    Duration? refreshSpan,
    bool clearRefreshFailure = false,
    Map<int, LazyState>? lazy,
  }) => TabLoaded(
    content: content ?? this.content,
    next: clearNext ? null : next ?? this.next,
    pagesLoaded: pagesLoaded ?? this.pagesLoaded,
    rowsLoaded: rowsLoaded ?? this.rowsLoaded,
    seenNext: seenNext ?? this.seenNext,
    paging: paging ?? this.paging,
    refreshing: refreshing ?? this.refreshing,
    refreshFailure: clearRefreshFailure
        ? null
        : refreshFailure ?? this.refreshFailure,
    refreshRetryAt: clearRefreshFailure
        ? null
        : refreshRetryAt ?? this.refreshRetryAt,
    refreshSpan: clearRefreshFailure ? null : refreshSpan ?? this.refreshSpan,
    lazy: lazy ?? this.lazy,
  );
}
