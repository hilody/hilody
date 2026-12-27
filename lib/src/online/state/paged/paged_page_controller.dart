import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/contract/script_call.dart';
import '../../domain/contract/source_scripts.dart';
import '../../domain/failure/online_failure.dart';
import '../browse/page_config.dart';
import '../browse/paged_runs.dart';
import '../online_browse_providers.dart';
import '../search/online_search_state.dart'
    show PagingFailed, PagingIdle, PagingLoading;
import 'paged_config_gate.dart';
import 'paged_key.dart';
import 'paged_page_state.dart';
import 'paged_tab.dart';

/// The page of one script call (genre page, a section's more page) of one
/// install generation. Runs only with ready scripts, the key's install row,
/// a script the key may run ([pagedScriptKey]) and no required setting
/// missing. First answer: see [pagedTabFromPage]. Core: [PagedRuns].
class OnlinePagedPageController extends Notifier<PagedPageState> {
  OnlinePagedPageController(this.key);

  final PagedKey key;

  PagedRuns<PageRead>? _runs;
  PagedConfigGate? _gate;
  bool _building = false; // [build] runs: the state is not readable yet
  PagedPageState _initial = const PagedPageLoading();
  bool _nextOwed = false; // a loadMore asked during a refresh

  String get _installId => key.browse.installId;

  @override
  PagedPageState build() {
    _nextOwed = false;
    final scripts = watchPageScripts(ref, _installId);
    final row = ref.watch(installedPluginProvider(_installId)).value;
    if (scripts is! SourceReady ||
        row == null ||
        row.installedAt != key.browse.installedAt ||
        row.packageSha256 != key.browse.packageSha256) {
      return const PagedPageLoading();
    }
    final script = pagedScriptKey(scripts.scripts, key.script);
    if (script == null) {
      return const PagedPageFailed.noScript();
    }
    final call = ScriptCall(
      installId: _installId,
      script: script,
      input: key.input,
    );
    final client = ref.read(onlineBrowseClientProvider);
    final runs = _runs = PagedRuns<PageRead>(
      logName: 'online.paged',
      call: (next, cancel) => client.page(
        scripts.scripts,
        call,
        next: next,
        cancel: cancel,
        aiOptions: null,
      ),
      nextToken: () => switch (_current) {
        PagedPageLoaded(:final tab) => tab.next,
        _ => null,
      },
      canRunNext: () => _current is PagedPageLoaded,
      apply: _apply,
      isMounted: () => ref.mounted,
    );
    final gate = _gate = PagedConfigGate(
      read: () => _current,
      write: _write,
      load: _load,
      loadNext: _loadNext,
    );
    final config = PageConfig(
      onMissing: gate.onMissing,
      onReady: gate.onReady,
      onChanged: gate.retryConfigFailure,
      onUnreadable: gate.onUnreadable,
    );
    ref.onDispose(() {
      config.dispose();
      runs.dispose();
      _runs = null;
    });
    ref.onCancel(runs.pause);
    ref.onResume(runs.resume);
    ref.listen(pluginConfigStatusProvider(_installId), (_, s) {
      config.update(s);
    });
    _building = true;
    _initial = const PagedPageLoading();
    gate.reset();
    try {
      config.update(ref.read(pluginConfigStatusProvider(_installId)));
    } finally {
      _building = false;
    }
    return _initial;
  }

  PagedPageState get _current => _building ? _initial : state;

  void _write(PagedPageState next) {
    if (_building) {
      _initial = next;
    } else if (ref.mounted) {
      state = next;
    }
  }

  void _apply(PagedLoad kind, OnlineResult<PageRead> result) {
    _write(pagedPageApply(_current, kind, result, DateTime.now()));
    if (kind != PagedLoad.refresh) return;
    final s = _current, owed = _nextOwed;
    _nextOwed = false;
    // Only after an answer: a failed refresh drops the owed ask.
    final next = result is OnlineOk && s is PagedPageLoaded ? s.tab.next : null;
    if (owed && next != null) _loadNext(s as PagedPageLoaded);
  }

  void _load() {
    _write(const PagedPageLoading());
    _runs?.start(PagedLoad.first);
  }

  void _loadNext(PagedPageLoaded s) {
    _write(PagedPageLoaded(s.tab.copyWith(paging: const PagingLoading())));
    _runs?.start(PagedLoad.next);
  }

  /// Loads the next page when none runs or failed (see [retry]); owed during
  /// a refresh.
  void loadMore() {
    final s = state;
    if (s is! PagedPageLoaded || s.tab.next == null) return;
    if (s.tab.refreshing) {
      _nextOwed = true;
      return;
    }
    final p = s.tab.paging;
    if (p is PagingLoading || p is PagingFailed) return;
    _loadNext(s);
  }

  /// Reads page 1 again; rows stay, a failure sets `refreshFailure`. Not
  /// loaded: like [retry]. While one runs, joins it. Completes when the run
  /// settles, at once while covered (the run waits), and on dispose.
  Future<void> refresh() {
    final runs = _runs;
    if (runs == null) return Future.value();
    final s = state;
    if (s is! PagedPageLoaded) return retry();
    if (s.tab.refreshing) return runs.settled();
    if (s.tab.refreshRetryAt?.isAfter(DateTime.now()) ?? false) {
      return Future.value();
    }
    _nextOwed = false;
    _write(
      PagedPageLoaded(
        s.tab.copyWith(
          refreshing: true,
          clearRefreshFailure: true,
          paging: const PagingIdle(),
        ),
      ),
    );
    runs.start(PagedLoad.refresh);
    return runs.settled();
  }

  /// Tries again what failed; waits out a rate limit. Completes with the run.
  Future<void> retry() {
    final runs = _runs;
    if (runs == null) return Future.value();
    if (_gate?.unreadable ?? false) {
      ref.invalidate(pluginConfigStatusProvider(_installId));
      return Future.value();
    }
    bool waiting(DateTime? at) => at != null && DateTime.now().isBefore(at);
    final s = state;
    if (s is PagedPageFailed) {
      if (!s.retryable || waiting(s.retryAt)) return Future.value();
      _load();
    } else if (s is PagedPageLoaded) {
      final p = s.tab.paging;
      if (s.tab.refreshFailure != null) return refresh();
      if (p is! PagingFailed || waiting(p.retryAt)) return Future.value();
      _loadNext(s);
    } else {
      return Future.value();
    }
    return runs.settled();
  }
}

final onlinePagedPageProvider = NotifierProvider.autoDispose
    .family<OnlinePagedPageController, PagedPageState, PagedKey>(
      OnlinePagedPageController.new,
    );
