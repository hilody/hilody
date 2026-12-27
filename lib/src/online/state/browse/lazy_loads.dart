import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import 'browse_scheduler.dart';
import 'home_loads.dart';
import 'tab_results.dart';
import 'tab_state.dart';

/// The lazy sections of a tab (sections whose cards load on their own).
class LazyLoads extends HomeLoads {
  LazyLoads({
    required super.client,
    required super.scripts,
    required super.scheduler,
    required super.readState,
    required super.writeState,
    required super.isMounted,
    required super.lastTitle,
  });

  /// Asks for the cards of [section] of tab [i]; ignored when it was asked
  /// for already or is not lazy.
  void requestLazy(int i, int section) {
    final s = ready;
    final loaded = s?.tabs[i].state;
    if (s == null || loaded is! TabLoaded) return;
    final content = loaded.content;
    if (content is! TabSections ||
        section < 0 ||
        section >= content.sections.length ||
        loaded.lazy.containsKey(section)) {
      return;
    }
    final call = content.sections[section].lazy;
    if (call == null) return;
    page = s.withTab(
      i,
      loaded.copyWith(lazy: {...loaded.lazy, section: const LazyLoading()}),
    );
    // The reload may replace this section: see [refreshEnded].
    if (loaded.refreshing) return;
    enqueue<PageRead>(
      i,
      BrowseLane.lazy,
      gen(i),
      (cancel) => client.lazy(scripts, call, cancel: cancel, aiOptions: null),
      (r) => _applyLazy(i, section, r),
      section: section,
    );
  }

  void _applyLazy(int i, int section, OnlineResult<PageRead> result) {
    final s = ready;
    final loaded = s?.tabs[i].state;
    if (s == null || loaded is! TabLoaded) return;
    page = s.withTab(
      i,
      tabAfterLazy(loaded, section, result, DateTime.now()) ??
          withoutLazy(loaded, section),
    );
  }

  /// The section left the screen: a waiting request is dropped, a running
  /// one finishes. A failed section is forgotten, so scrolling back asks
  /// again.
  void dropLazy(int i, int section) {
    final s = ready;
    final loaded = s?.tabs[i].state;
    if (s == null || loaded is! TabLoaded) return;
    final drop = switch (loaded.lazy[section]) {
      LazyLoading() => scheduler.dropLazy(i, section),
      LazyFailed() => true,
      _ => false,
    };
    if (drop) page = s.withTab(i, withoutLazy(loaded, section));
  }
}
