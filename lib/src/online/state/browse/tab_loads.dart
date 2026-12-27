import '../../domain/contract/home_answer.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import '../search/online_search_state.dart'
    show PagingFailed, PagingIdle, PagingLoading;
import 'browse_scheduler.dart';
import 'lazy_loads.dart';
import 'source_page_state.dart';
import 'tab_results.dart';
import 'tab_state.dart';

/// Every load of a source page: `home`, the first load, later pages and lazy
/// sections of each tab, and the reload of the current tab.
class TabLoads extends LazyLoads {
  TabLoads({
    required super.client,
    required super.scripts,
    required super.scheduler,
    required super.readState,
    required super.writeState,
    required super.isMounted,
    required super.lastTitle,
  });

  /// Tabs whose next page was asked for during their reload.
  final _owedNext = <int>{};

  /// Loads the next page of tab [i], only when nothing
  /// ran or failed there: a failed page waits for [retryNext], so scrolling
  /// never asks again by itself.
  void loadNext(int i) => _startNext(i, retry: false);

  /// Asks again for the next page of tab [i] that failed.
  void retryNext(int i) => _startNext(i, retry: true);

  void _startNext(int i, {required bool retry}) {
    final s = ready;
    final tab = s?.tabs[i];
    final state = tab?.state;
    final call = tab?.call;
    if (s == null || state is! TabLoaded || call == null) return;
    final token = state.next;
    if (token == null) return;
    // The token belongs to the list the reload is about to replace.
    if (state.refreshing) {
      _owedNext.add(i);
      return;
    }
    final paging = state.paging;
    if (retry ? paging is! PagingFailed : paging is! PagingIdle) return;
    page = s.withTab(i, state.copyWith(paging: const PagingLoading()));
    enqueue<PageRead>(
      i,
      BrowseLane.next,
      gen(i),
      (cancel) => client.page(
        scripts,
        call,
        next: token,
        cancel: cancel,
        aiOptions: null,
      ),
      (r) => _applyNext(i, r),
    );
  }

  void _applyNext(int i, OnlineResult<PageRead> result) {
    final s = ready;
    final loaded = s?.tabs[i].state;
    if (s == null || loaded is! TabLoaded) return;
    page = s.withTab(
      i,
      tabAfterNext(loaded, result, DateTime.now()) ??
          loaded.copyWith(paging: const PagingIdle()),
    );
  }

  /// Drops what waits for tab [i] (the user left it) and puts its state
  /// back. A run already in flight finishes.
  void leave(int i) {
    final dropped = scheduler.dropTab(i);
    final s = ready;
    if (dropped.isEmpty || s == null) return;
    var tab = s.tabs[i].state;
    for (final t in dropped) {
      tab = revertTask(i, tab, t.lane, t.section);
    }
    page = s.withTab(i, tab);
  }

  /// Reloads tab [i] (the whole page when it is the only one). The content
  /// stays until the answer. The future completes however the reload ends:
  /// answered, failed, taken over by a newer load, dropped or the page gone.
  Future<void> refresh(int i) {
    final s = ready;
    final tab = s?.tabs[i];
    final loaded = tab?.state;
    if (s == null || tab == null || loaded is! TabLoaded) {
      return Future.value();
    }
    if (loaded.refreshRetryAt?.isAfter(DateTime.now()) ?? false) {
      return Future.value();
    }
    final done = awaitRefresh(i);
    if (loaded.refreshing) return done;
    _owedNext.remove(i);
    final call = tab.call;
    final generation = bump(call == null ? homeTab : i);
    if (call == null) bump(i); // lazy and next loads of the single page
    dropWaiting(i);
    page = s.withTab(
      i,
      loaded.copyWith(
        refreshing: true,
        clearRefreshFailure: true,
        paging: const PagingIdle(),
        // A lazy answer on its way is dropped with the generation.
        lazy: {
          for (final e in loaded.lazy.entries)
            if (e.value is! LazyLoading) e.key: e.value,
        },
      ),
    );
    if (call == null) {
      enqueue<HomeRead>(
        homeTab,
        BrowseLane.first,
        generation,
        (cancel) => client.home(scripts, cancel: cancel, aiOptions: null),
        _applyHomeRefresh,
        settled: () => completeRefresh(i),
      );
    } else {
      enqueue<PageRead>(
        i,
        BrowseLane.first,
        generation,
        (cancel) => client.page(scripts, call, cancel: cancel, aiOptions: null),
        (r) => _applyRefresh(i, r),
        settled: () => completeRefresh(i),
      );
    }
    return done;
  }

  void _applyRefresh(int i, OnlineResult<PageRead> result) {
    final s = ready;
    final loaded = s?.tabs[i].state;
    if (s == null || loaded is! TabLoaded) return;
    page = s.withTab(
      i,
      tabAfterRefresh(loaded, result, DateTime.now()) ?? refreshEnded(loaded),
    );
    if (_owedNext.remove(i) && _mayAskAgain(i, result)) loadNext(i);
    if (result is OnlineFailed) _askOwedLazy(i, loaded, result);
  }

  /// Whether what was asked during a reload may run now: not after an
  /// abandoned one, nor while the source asks to wait.
  bool _mayAskAgain<T>(int i, OnlineResult<T> result) {
    final tab = ready?.tabs[i].state;
    return result is! OnlineAbandoned<T> &&
        tab is TabLoaded &&
        tab.refreshRetryAt == null;
  }

  /// The old sections stay after a failed reload: loads those asked for
  /// meanwhile. [before] is the tab as it was then.
  void _askOwedLazy<T>(int i, TabLoaded before, OnlineResult<T> result) {
    if (!_mayAskAgain(i, result)) return;
    for (final e in before.lazy.entries) {
      if (e.value is LazyLoading) requestLazy(i, e.key);
    }
  }

  void _applyHomeRefresh(OnlineResult<HomeRead> result) {
    final s = ready;
    final loaded = s?.tabs[0].state;
    if (s == null || loaded is! TabLoaded) return;
    switch (result) {
      case OnlineOk(:final value):
        showHome(value.answer);
      case OnlineFailed(:final failure):
        page = s.withTab(0, refreshFailed(loaded, failure, DateTime.now()));
        _askOwedLazy(0, loaded, result);
      case OnlineAbandoned():
        page = s.withTab(0, refreshEnded(loaded));
    }
  }

  /// A failure the user's settings may have fixed tries again: the page, the
  /// shown tab, or a later page that failed (the rows stay).
  void retryConfigFailure() {
    final s = page;
    if (s is SourcePageFailed) {
      if (isConfigFailure(s.failure)) loadHome();
      return;
    }
    if (s is! SourcePageReady) return;
    final tab = s.tabs[s.selected].state;
    if (tab is TabFailed && isConfigFailure(tab.failure)) {
      requestFirst(s.selected);
    } else if (tab is TabLoaded) {
      final paging = tab.paging;
      if (paging is PagingFailed && isConfigFailure(paging.failure)) {
        retryNext(s.selected);
      }
    }
  }

  void dispose() {
    closed = true;
    scheduler.dispose();
    completeAllRefreshes();
  }
}
