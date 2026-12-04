import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/source_scripts.dart';
import '../../domain/failure/online_failure.dart';
import '../online_browse_providers.dart';
import '../search/online_search_state.dart' show PagingFailed;
import 'browse_key.dart';
import 'browse_scheduler.dart';
import 'last_tab_setting.dart';
import 'page_config.dart';
import 'source_page_state.dart';
import 'tab_loads.dart';
import 'tab_state.dart';

/// The source page of one install generation: `home`, its tabs, and the
/// loads of each tab. Runs only when the install's scripts are ready and the
/// install row is the one the key was made from; with a required setting
/// missing nothing runs at all.
///
/// With no visible listener the scheduler stops submitting; waiting work
/// goes on when the page is seen again.
class SourcePageController extends Notifier<SourcePageState> {
  SourcePageController(this.key);

  final BrowseKey key;
  TabLoads? _loads;

  /// True while [build] runs: the state cannot be read or written yet.
  bool _building = false;
  SourcePageState _initial = const SourcePageLoading();
  bool _started = false;

  /// The settings could not be read: the page shows a failure and a retry
  /// reads them again instead of running `home`.
  bool _unreadable = false;

  @override
  SourcePageState build() {
    final scripts = ref.watch(onlineSourceScriptsProvider(key.installId));
    final row = ref.watch(installedPluginProvider(key.installId)).value;
    if (scripts is! SourceReady ||
        row == null ||
        row.installedAt != key.installedAt ||
        row.packageSha256 != key.packageSha256) {
      return const SourcePageLoading();
    }
    final scheduler = BrowseScheduler();
    final loads = _loads = TabLoads(
      client: ref.read(onlineBrowseClientProvider),
      scripts: scripts.scripts,
      scheduler: scheduler,
      readState: () => _building ? _initial : state,
      writeState: _write,
      isMounted: () => ref.mounted,
      lastTitle: () => ref.read(lastTabsProvider).titles[key.installId],
    );
    final config = PageConfig(
      onMissing: _onMissing,
      onReady: _onReady,
      onChanged: loads.retryConfigFailure,
      onUnreadable: _onUnreadable,
    );
    ref.onDispose(() {
      config.dispose();
      loads.dispose();
      _loads = null;
    });
    // Life-cycle callbacks only flip the scheduler's flag.
    ref.onCancel(scheduler.pause);
    ref.onResume(scheduler.resume);
    ref.listen(
      pluginConfigStatusProvider(key.installId),
      (_, status) => config.update(status),
    );
    _building = true;
    _initial = const SourcePageLoading();
    _started = false;
    _unreadable = false;
    try {
      config.update(ref.read(pluginConfigStatusProvider(key.installId)));
    } finally {
      _building = false;
    }
    return _initial;
  }

  void _write(SourcePageState next) {
    if (_building) {
      _initial = next;
    } else if (ref.mounted) {
      state = next;
    }
  }

  void _onMissing(List<String> titles) {
    final s = _building ? _initial : state;
    if (_started && s is! SourcePageNeedsConfig) return;
    _write(SourcePageNeedsConfig(titles));
  }

  void _onUnreadable() {
    final s = _building ? _initial : state;
    if (s is! SourcePageLoading) return;
    _unreadable = true;
    _write(const SourcePageFailed(OnlineFailure(OnlineFailureKind.internal)));
  }

  void _onReady() {
    final s = _building ? _initial : state;
    if (_unreadable) {
      _unreadable = false;
      _started = true;
      _loads?.loadHome();
      return;
    }
    if (!_started && (s is SourcePageLoading || s is SourcePageNeedsConfig)) {
      _started = true;
      _loads?.loadHome();
    } else if (s is SourcePageNeedsConfig) {
      _loads?.loadHome();
    } else {
      _loads?.retryConfigFailure();
    }
  }

  /// A tab was settled on (a tap, a key or a swipe that came to rest): the
  /// tab left drops its waiting work, the new one loads if it has not.
  void select(int i) {
    final loads = _loads;
    final s = state;
    if (loads == null || s is! SourcePageReady) return;
    if (i == s.selected || i < 0 || i >= s.tabs.length) return;
    loads.leave(s.selected);
    final title = s.tabs[i].title;
    if (title != null) {
      ref.read(lastTabsProvider.notifier).remember(key.installId, title);
    }
    // `leave` changed the tabs: read them again.
    final left = state;
    if (left is! SourcePageReady) return;
    state = left.withSelected(i);
    if (left.tabs[i].state is TabIdle) loads.requestFirst(i);
  }

  /// Tries again what failed: `home`, or the shown tab, or its next page.
  /// Waits for the end of a rate limit. [tab] defaults to the selected one.
  void retry([int? tab]) {
    final loads = _loads;
    final s = state;
    if (loads == null) return;
    final now = DateTime.now();
    bool waiting(DateTime? at) => at != null && now.isBefore(at);
    if (_unreadable) {
      ref.invalidate(pluginConfigStatusProvider(key.installId));
    } else if (s is SourcePageFailed) {
      if (!waiting(s.retryAt)) loads.loadHome();
    } else if (s is SourcePageReady) {
      final at = tab ?? s.selected;
      if (at < 0 || at >= s.tabs.length) return;
      final tabState = s.tabs[at].state;
      if (tabState is TabFailed && !waiting(tabState.retryAt)) {
        loads.requestFirst(at);
      } else if (tabState is TabLoaded) {
        final paging = tabState.paging;
        if (paging is PagingFailed && !waiting(paging.retryAt)) {
          loads.retryNext(at);
        }
      }
    }
  }

  /// Reloads the shown tab; the future always completes.
  Future<void> refresh() {
    final loads = _loads;
    final s = state;
    if (loads == null) return Future.value();
    if (s is SourcePageReady && s.tabs[s.selected].state is TabLoaded) {
      return loads.refresh(s.selected);
    }
    // Nothing loaded to keep: a reload is a retry of what failed.
    retry();
    return Future.value();
  }

  /// The end of a flat list is near; [tab] defaults to the selected one.
  void loadMore([int? tab]) {
    final s = state;
    if (s is! SourcePageReady) return;
    final at = tab ?? s.selected;
    if (at < 0 || at >= s.tabs.length) return;
    _loads?.loadNext(at);
  }

  void requestLazy(int tab, int section) => _loads?.requestLazy(tab, section);

  void dropLazy(int tab, int section) => _loads?.dropLazy(tab, section);
}

final sourcePageProvider = NotifierProvider.autoDispose
    .family<SourcePageController, SourcePageState, BrowseKey>(
      SourcePageController.new,
    );
