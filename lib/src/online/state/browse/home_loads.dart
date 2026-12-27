import '../../domain/contract/home_answer.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import '../search/rate_limit_window.dart';
import 'browse_runs.dart';
import 'browse_scheduler.dart';
import 'source_page_state.dart';
import 'tab_results.dart';
import 'tab_state.dart';

/// `home` and the first load of each tab.
class HomeLoads extends BrowseRuns {
  HomeLoads({
    required super.client,
    required super.scripts,
    required super.scheduler,
    required super.readState,
    required super.writeState,
    required super.isMounted,
    required this.lastTitle,
  });

  /// The title of the tab the user left this source on, or null.
  final String? Function() lastTitle;

  void loadHome() {
    completeAllRefreshes();
    scheduler.dropAll();
    bumpAll();
    final generation = bump(homeTab);
    page = const SourcePageLoading();
    enqueue<HomeRead>(
      homeTab,
      BrowseLane.first,
      generation,
      (cancel) => client.home(scripts, cancel: cancel, aiOptions: null),
      _applyHome,
    );
  }

  void _applyHome(OnlineResult<HomeRead> result) {
    final now = DateTime.now();
    switch (result) {
      case OnlineAbandoned():
        page = const SourcePageFailed(
          OnlineFailure(OnlineFailureKind.internal),
        );
      case OnlineFailed(:final failure):
        final at = retryAtOf(failure, now);
        page = SourcePageFailed(failure, at, rateSpanOf(at, now));
      case OnlineOk(:final value):
        showHome(value.answer);
    }
  }

  /// Shows an answer of `home` as the page.
  void showHome(HomeAnswer answer) {
    switch (answer) {
      case HomePage(page: final p):
        page = SourcePageReady(
          tabs: [TabEntry(state: tabFromPage(p, ignoreNext: true))],
          selected: 0,
          singlePage: true,
        );
      case HomeTabs(:final tabs):
        if (tabs.isEmpty) {
          page = const SourcePageFailed(
            OnlineFailure(OnlineFailureKind.invalidOutput),
          );
          return;
        }
        final title = lastTitle();
        final at = tabs.indexWhere((t) => t.title == title);
        final selected = at < 0 ? 0 : at;
        page = SourcePageReady(
          tabs: [
            for (final t in tabs)
              TabEntry(title: t.title, call: t.call, state: const TabIdle()),
          ],
          selected: selected,
          singlePage: false,
        );
        requestFirst(selected);
    }
  }

  // ---- first load

  /// Loads tab [i] from the start (first load or retry).
  void requestFirst(int i) {
    final s = ready;
    final call = s?.tabs[i].call;
    if (s == null || call == null) return;
    completeRefresh(i);
    dropWaiting(i);
    final generation = bump(i);
    page = s.withTab(i, const TabLoading());
    enqueue<PageRead>(
      i,
      BrowseLane.first,
      generation,
      (cancel) => client.page(scripts, call, cancel: cancel, aiOptions: null),
      (r) => _applyFirst(i, r),
    );
  }

  void _applyFirst(int i, OnlineResult<PageRead> result) {
    final s = ready;
    if (s == null) return;
    if (result case OnlineFailed(:final failure)
        when failure.kind == OnlineFailureKind.network) {
      // The connection is gone: the page says so when the tab is the one
      // shown; another tab just waits to be asked again.
      page = i == s.selected
          ? SourcePageFailed(failure)
          : s.withTab(i, const TabIdle());
      return;
    }
    page = s.withTab(
      i,
      tabAfterFirst(result, DateTime.now()) ?? const TabIdle(),
    );
  }
}
