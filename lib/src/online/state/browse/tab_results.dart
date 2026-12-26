import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import '../search/online_search_state.dart'
    show PagingFailed, PagingIdle, PagingState;
import '../search/rate_limit_window.dart';
import 'flat_merge.dart';
import 'tab_state.dart';

/// The loaded tab for the first page of a tab, or of a single-page `home`
/// ([ignoreNext]: such a page is not paged). Sections as given; a flat list
/// is capped and deduped.
TabLoaded tabFromPage(OnlinePage page, {bool ignoreNext = false}) {
  if (page.flat) {
    final flat = firstFlat(page);
    return ignoreNext ? flat.copyWith(clearNext: true) : flat;
  }
  final sections = [
    for (final s in page.sections)
      if (s.cards.isNotEmpty || s.lazy != null) s,
  ];
  return TabLoaded(
    content: TabSections(sections),
    rowsLoaded: sections.fold(0, (n, s) => n + s.cards.length),
  );
}

/// What a first load of a tab turned into; null = abandoned, keep the state.
TabState? tabAfterFirst(
  OnlineResult<PageRead> result,
  DateTime now, {
  bool ignoreNext = false,
}) => switch (result) {
  OnlineAbandoned() => null,
  OnlineFailed(:final failure) => failedTab(failure, now),
  OnlineOk(:final value) => tabFromPage(value.page, ignoreNext: ignoreNext),
};

TabFailed failedTab(OnlineFailure failure, DateTime now) {
  final at = retryAtOf(failure, now);
  return TabFailed(failure, at, rateSpanOf(at, now));
}

PagingState pagingFailure(OnlineFailure failure, DateTime now) {
  final at = retryAtOf(failure, now);
  return PagingFailed(failure, at, rateSpanOf(at, now));
}

/// A later page; null = abandoned.
TabLoaded? tabAfterNext(
  TabLoaded loaded,
  OnlineResult<PageRead> result,
  DateTime now,
) => switch (result) {
  OnlineAbandoned() => null,
  OnlineFailed(:final failure) => loaded.copyWith(
    paging: pagingFailure(failure, now),
  ),
  OnlineOk(:final value) => mergeFlat(
    loaded,
    value.page,
  ).copyWith(paging: const PagingIdle()),
};

/// The cards of lazy section [section]; null = abandoned.
TabLoaded? tabAfterLazy(
  TabLoaded loaded,
  int section,
  OnlineResult<PageRead> result,
  DateTime now,
) {
  final LazyState lazy;
  switch (result) {
    case OnlineAbandoned():
      return null;
    case OnlineFailed(:final failure):
      final at = retryAtOf(failure, now);
      lazy = LazyFailed(failure, at, rateSpanOf(at, now));
    case OnlineOk(:final value):
      lazy = LazyLoaded([for (final s in value.page.sections) ...s.cards]);
  }
  return loaded.copyWith(lazy: {...loaded.lazy, section: lazy});
}

/// A reload of a loaded tab: the new content replaces the old and resets
/// paging and lazy sections; a failure keeps the content. Null = abandoned
/// (the caller clears `refreshing`).
TabLoaded? tabAfterRefresh(
  TabLoaded loaded,
  OnlineResult<PageRead> result,
  DateTime now, {
  bool ignoreNext = false,
}) => switch (result) {
  OnlineAbandoned() => null,
  OnlineFailed(:final failure) => refreshFailed(loaded, failure, now),
  OnlineOk(:final value) => tabFromPage(value.page, ignoreNext: ignoreNext),
};

/// [loaded] with its reload over and the old content kept. A lazy section
/// asked during the reload was never run: forgotten, so it can be asked again.
TabLoaded refreshEnded(TabLoaded loaded) => loaded.copyWith(
  refreshing: false,
  lazy: {
    for (final e in loaded.lazy.entries)
      if (e.value is! LazyLoading) e.key: e.value,
  },
);

/// A reload that failed, with its rate limit fixed as of [now].
TabLoaded refreshFailed(TabLoaded loaded, OnlineFailure failure, DateTime now) {
  final at = retryAtOf(failure, now);
  return refreshEnded(loaded).copyWith(
    refreshFailure: failure,
    refreshRetryAt: at,
    refreshSpan: rateSpanOf(at, now),
  );
}

/// Whether a failure is one the user's settings can fix.
bool isConfigFailure(OnlineFailure failure) => const {
  OnlineFailureKind.needsConfig,
  OnlineFailureKind.authRequired,
  OnlineFailureKind.authFailed,
}.contains(failure.kind);

/// [loaded] without the lazy state of [section].
TabLoaded withoutLazy(TabLoaded loaded, int section) =>
    loaded.copyWith(lazy: {...loaded.lazy}..remove(section));
