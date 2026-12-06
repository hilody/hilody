import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/contract/script_call.dart';
import '../../domain/contract/source_scripts.dart';
import '../../domain/failure/online_failure.dart';
import '../browse/page_config.dart';
import '../browse/paged_runs.dart';
import '../browse/tab_results.dart' show isConfigFailure;
import '../online_browse_providers.dart';
import '../search/online_search_state.dart' show PagingFailed, PagingLoading;
import 'genre_key.dart';
import 'genre_page_state.dart';
import 'genre_tab.dart';

/// The page of one genre of one install generation. Runs only when the
/// install's scripts are ready and the install row is the one the key was
/// made from; with a required setting missing nothing runs at all. The first
/// answer becomes a flat list (paged by `next`) or sections (not paged), see
/// [genreTabFromPage]. The run core is [PagedRuns].
class OnlineGenrePageController extends Notifier<GenrePageState> {
  OnlineGenrePageController(this.key);

  final GenreKey key;

  PagedRuns<PageRead>? _runs;

  /// True while [build] runs: the state cannot be read or written yet.
  bool _building = false;
  GenrePageState _initial = const GenrePageLoading();
  bool _started = false;

  /// The settings could not be read: a retry reads them again.
  bool _unreadable = false;

  String get _installId => key.browse.installId;

  ScriptCall get _call =>
      ScriptCall(installId: _installId, script: 'genre', input: key.input);

  @override
  GenrePageState build() {
    final scripts = ref.watch(onlineSourceScriptsProvider(_installId));
    final row = ref.watch(installedPluginProvider(_installId)).value;
    if (scripts is! SourceReady ||
        row == null ||
        row.installedAt != key.browse.installedAt ||
        row.packageSha256 != key.browse.packageSha256) {
      return const GenrePageLoading();
    }
    final client = ref.read(onlineBrowseClientProvider);
    final runs = _runs = PagedRuns<PageRead>(
      logName: 'online.genre',
      call: (next, cancel) =>
          client.page(scripts.scripts, _call, next: next, cancel: cancel),
      nextToken: () {
        final s = _current;
        return s is GenrePageLoaded ? s.tab.next : null;
      },
      canRunNext: () => _current is GenrePageLoaded,
      apply: _apply,
      isMounted: () => ref.mounted,
    );
    final config = PageConfig(
      onMissing: _onMissing,
      onReady: _onReady,
      onChanged: _retryConfigFailure,
      onUnreadable: _onUnreadable,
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
    _initial = const GenrePageLoading();
    _started = false;
    _unreadable = false;
    try {
      config.update(ref.read(pluginConfigStatusProvider(_installId)));
    } finally {
      _building = false;
    }
    return _initial;
  }

  GenrePageState get _current => _building ? _initial : state;

  void _write(GenrePageState next) {
    if (_building) {
      _initial = next;
    } else if (ref.mounted) {
      state = next;
    }
  }

  void _apply(PagedLoad kind, OnlineResult<PageRead> result) =>
      _write(genrePageApply(_current, kind, result, DateTime.now()));

  void _load() {
    _write(const GenrePageLoading());
    _runs?.start(PagedLoad.first);
  }

  void _loadNext(GenrePageLoaded s) {
    _write(GenrePageLoaded(s.tab.copyWith(paging: const PagingLoading())));
    _runs?.start(PagedLoad.next);
  }

  void _onMissing(List<String> titles) {
    if (_started && _current is! GenrePageNeedsConfig) return;
    _write(GenrePageNeedsConfig(titles));
  }

  void _onUnreadable() {
    if (_current is! GenrePageLoading) return;
    _unreadable = true;
    _write(const GenrePageFailed(OnlineFailure(OnlineFailureKind.internal)));
  }

  void _onReady() {
    final s = _current;
    if (_unreadable) {
      _unreadable = false;
      _started = true;
      _load();
    } else if (!_started &&
        (s is GenrePageLoading || s is GenrePageNeedsConfig)) {
      _started = true;
      _load();
    } else if (s is GenrePageNeedsConfig) {
      _load();
    } else {
      _retryConfigFailure();
    }
  }

  /// A failure the settings may have fixed tries again.
  void _retryConfigFailure() {
    final s = _current;
    if (s is GenrePageFailed && isConfigFailure(s.failure)) {
      _load();
    } else if (s is GenrePageLoaded) {
      final p = s.tab.paging;
      if (p is PagingFailed && isConfigFailure(p.failure)) _loadNext(s);
    }
  }

  /// Loads the next page when there is one and nothing runs or failed there
  /// (a failed page waits for [retry]).
  void loadMore() {
    final s = state;
    if (s is! GenrePageLoaded || s.tab.next == null) return;
    final p = s.tab.paging;
    if (p is PagingLoading || p is PagingFailed) return;
    _loadNext(s);
  }

  /// Tries again what failed (first or later page); waits out a rate limit.
  /// The future always completes: at the end of that run, at once when
  /// nothing starts, and on dispose.
  Future<void> retry() {
    final runs = _runs;
    if (runs == null) return Future.value();
    if (_unreadable) {
      ref.invalidate(pluginConfigStatusProvider(_installId));
      return Future.value();
    }
    final now = DateTime.now();
    bool waiting(DateTime? at) => at != null && now.isBefore(at);
    final s = state;
    if (s is GenrePageFailed && !waiting(s.retryAt)) {
      _load();
    } else if (s is GenrePageLoaded) {
      final p = s.tab.paging;
      if (p is! PagingFailed || waiting(p.retryAt)) return Future.value();
      _loadNext(s);
    } else {
      return Future.value();
    }
    return runs.settled();
  }
}

final onlineGenrePageProvider = NotifierProvider.autoDispose
    .family<OnlineGenrePageController, GenrePageState, GenreKey>(
      OnlineGenrePageController.new,
    );
