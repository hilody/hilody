import 'dart:async';

import 'package:logging/logging.dart';

import '../../../plugins/data/run/run_cancel.dart';
import '../../data/run/online_browse_client.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/failure/online_failure.dart';
import '../search/online_search_state.dart' show PagingIdle;
import 'browse_scheduler.dart';
import 'source_page_state.dart';
import 'tab_results.dart';
import 'tab_state.dart';

final _log = Logger('online.browse');

/// What the loads of one page share: the client and scripts, the scheduler,
/// access to the page state and one generation counter per tab.
///
/// A generation moves up whenever a load of its tab starts over (first load,
/// retry, refresh): an answer that carries an older number is dropped. Logs
/// kinds and counts only, never titles, links or inputs.
class BrowseRuns {
  BrowseRuns({
    required this.client,
    required this.scripts,
    required this.scheduler,
    required this.readState,
    required this.writeState,
    required this.isMounted,
  });

  final OnlineBrowseClient client;
  final DeclaredScripts scripts;
  final BrowseScheduler scheduler;
  final SourcePageState Function() readState;
  final void Function(SourcePageState) writeState;
  final bool Function() isMounted;
  final _gens = <int, int>{};
  int _counter = 0;
  int _floor = 0;

  /// Set when the page is rebuilt or disposed: nothing of this object lands
  /// in the state any more, even if the notifier is mounted again.
  bool closed = false;
  final _refreshWaiters = <int, List<Completer<void>>>{};

  SourcePageState get page => readState();
  set page(SourcePageState s) => writeState(s);

  /// The loaded page, or null in any other state.
  SourcePageReady? get ready {
    final s = readState();
    return s is SourcePageReady ? s : null;
  }

  int gen(int tab) => _gens[tab] ?? _floor;

  /// Starts a new generation of [tab] and returns it. Numbers never repeat.
  int bump(int tab) => _gens[tab] = ++_counter;

  /// Starts a new generation of every tab at once (the page starts over).
  void bumpAll() {
    _gens.clear();
    _floor = ++_counter;
  }

  /// [tab] with the waiting work of [lane] taken back (it was dropped or
  /// given up). Completes the wait for a reload when that was the work.
  TabState revertTask(int index, TabState tab, BrowseLane lane, int? section) {
    switch (lane) {
      case BrowseLane.first:
        completeRefresh(index);
        return tab is TabLoaded
            ? tab.copyWith(refreshing: false)
            : const TabIdle();
      case BrowseLane.next:
        return tab is TabLoaded
            ? tab.copyWith(paging: const PagingIdle())
            : tab;
      case BrowseLane.lazy:
        return tab is TabLoaded && section != null
            ? withoutLazy(tab, section)
            : tab;
    }
  }

  /// Starts a load over: what waits for [tab] (and for the single page's
  /// `home`) is dropped, so an old task cannot swallow the new request.
  void dropWaiting(int tab) {
    scheduler.dropTab(tab);
    if (tab == 0 && ready?.singlePage == true) scheduler.dropTab(homeTab);
  }

  bool stale(int tab, int generation) =>
      closed || !isMounted() || gen(tab) != generation;

  /// Queues [call] on the scheduler. Its answer goes to [apply] unless the
  /// load is stale; a `pluginChanged` answer (the plugin was updated under
  /// the run) is retried once, silently, for the shown tab only. [settled] runs when the task ended
  /// for good, stale or not.
  bool enqueue<T>(
    int tab,
    BrowseLane lane,
    int generation,
    Future<OnlineResult<T>> Function(RunCancel cancel) call,
    void Function(OnlineResult<T> result) apply, {
    int? section,
    void Function()? settled,
    bool retried = false,
  }) {
    final queued = scheduler.request(
      BrowseTask(
        tab: tab,
        lane: lane,
        section: section,
        run: (cancel) async {
          OnlineResult<T> result;
          try {
            result = await call(cancel);
          } on Object catch (e, st) {
            _log.severe('browse call crashed: ${e.runtimeType}', null, st);
            result = const OnlineFailed(
              OnlineFailure(OnlineFailureKind.internal),
            );
          }
          if (stale(tab, generation)) {
            settled?.call();
            return;
          }
          if (!retried &&
              result is OnlineFailed<T> &&
              result.failure.kind == OnlineFailureKind.pluginChanged) {
            final s = ready;
            if (tab == homeTab || (s != null && tab == s.selected)) {
              if (enqueue(
                tab,
                lane,
                generation,
                call,
                apply,
                section: section,
                settled: settled,
                retried: true,
              )) {
                return;
              }
            } else if (s != null && tab < s.tabs.length) {
              // The tab was left meanwhile: no retry, back to what it was.
              page = s.withTab(
                tab,
                revertTask(tab, s.tabs[tab].state, lane, section),
              );
              settled?.call();
              return;
            }
          }
          apply(result);
          settled?.call();
        },
      ),
    );
    if (!queued) settled?.call();
    return queued;
  }

  /// A future that completes when the reload of tab [i] ends (see
  /// [completeRefresh]).
  Future<void> awaitRefresh(int i) {
    final done = Completer<void>();
    _refreshWaiters.putIfAbsent(i, () => []).add(done);
    return done.future;
  }

  /// Ends every wait for a reload of tab [i]: answered, failed, taken over,
  /// dropped or gone.
  void completeRefresh(int i) {
    final waiters = _refreshWaiters.remove(i);
    if (waiters == null) return;
    for (final c in waiters) {
      if (!c.isCompleted) c.complete();
    }
  }

  void completeAllRefreshes() {
    for (final i in _refreshWaiters.keys.toList()) {
      completeRefresh(i);
    }
  }
}
