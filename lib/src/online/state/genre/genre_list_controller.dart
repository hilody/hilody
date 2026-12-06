import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/data/run/run_cancel.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/genre_list.dart';
import '../../domain/contract/source_scripts.dart';
import '../../domain/failure/online_failure.dart';
import '../browse/browse_key.dart';
import '../browse/page_config.dart';
import '../browse/paged_runs.dart';
import '../browse/tab_results.dart' show isConfigFailure;
import '../online_browse_providers.dart';
import '../search/rate_limit_window.dart';
import 'genre_list_state.dart';

/// The Thể loại list of one install generation. Runs only when the install's
/// scripts are ready and the install row is the one the key was made from;
/// with a required setting missing nothing runs at all. One run (no paging):
/// the run core is [PagedRuns].
class OnlineGenreListController extends Notifier<GenreListState> {
  OnlineGenreListController(this.key);

  final BrowseKey key;

  PagedRuns<GenreListRead>? _runs;

  /// True while [build] runs: the state cannot be read or written yet.
  bool _building = false;
  GenreListState _initial = const GenreListLoading();
  bool _started = false;

  /// The settings could not be read: a retry reads them again.
  bool _unreadable = false;

  @override
  GenreListState build() {
    final scripts = ref.watch(onlineSourceScriptsProvider(key.installId));
    final row = ref.watch(installedPluginProvider(key.installId)).value;
    if (scripts is! SourceReady ||
        row == null ||
        row.installedAt != key.installedAt ||
        row.packageSha256 != key.packageSha256) {
      return const GenreListLoading();
    }
    final client = ref.read(onlineBrowseClientProvider);
    final runs = _runs = PagedRuns<GenreListRead>(
      logName: 'online.genres',
      call: (_, RunCancel cancel) =>
          client.genres(scripts.scripts, cancel: cancel),
      nextToken: () => null,
      canRunNext: () => false,
      apply: (_, result) => _write(_after(result)),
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
    // Life-cycle callbacks never touch the state.
    ref.onCancel(runs.pause);
    ref.onResume(runs.resume);
    ref.listen(pluginConfigStatusProvider(key.installId), (_, s) {
      config.update(s);
    });
    _building = true;
    _initial = const GenreListLoading();
    _started = false;
    _unreadable = false;
    try {
      config.update(ref.read(pluginConfigStatusProvider(key.installId)));
    } finally {
      _building = false;
    }
    return _initial;
  }

  GenreListState get _current => _building ? _initial : state;

  void _write(GenreListState next) {
    if (_building) {
      _initial = next;
    } else if (ref.mounted) {
      state = next;
    }
  }

  /// Nobody but this class cancels a run, so an abandoned answer would hang
  /// the page: it shows as a failure instead.
  GenreListState _after(OnlineResult<GenreListRead> result) => switch (result) {
    OnlineOk(:final value) => GenreListLoaded(value.list),
    OnlineFailed(:final failure) => _failed(failure),
    OnlineAbandoned() => const GenreListFailed(
      OnlineFailure(OnlineFailureKind.internal),
    ),
  };

  GenreListFailed _failed(OnlineFailure failure) {
    final now = DateTime.now();
    final at = retryAtOf(failure, now);
    return GenreListFailed(failure, at, rateSpanOf(at, now));
  }

  void _load() {
    _write(const GenreListLoading());
    _runs?.start(PagedLoad.first);
  }

  void _onMissing(List<String> titles) {
    if (_started && _current is! GenreListNeedsConfig) return;
    _write(GenreListNeedsConfig(titles));
  }

  void _onUnreadable() {
    if (_current is! GenreListLoading) return;
    _unreadable = true;
    _write(const GenreListFailed(OnlineFailure(OnlineFailureKind.internal)));
  }

  void _onReady() {
    final s = _current;
    if (_unreadable) {
      _unreadable = false;
      _started = true;
      _load();
    } else if (!_started &&
        (s is GenreListLoading || s is GenreListNeedsConfig)) {
      _started = true;
      _load();
    } else if (s is GenreListNeedsConfig) {
      _load();
    } else {
      _retryConfigFailure();
    }
  }

  /// A failure the settings may have fixed tries again.
  void _retryConfigFailure() {
    final s = _current;
    if (s is GenreListFailed && isConfigFailure(s.failure)) _load();
  }

  /// Tries the list again. Waits for the end of a rate limit. The future
  /// always completes: when that run ends, at once when nothing starts, and
  /// when the page is disposed.
  Future<void> retry() {
    final runs = _runs;
    if (runs == null) return Future.value();
    if (_unreadable) {
      ref.invalidate(pluginConfigStatusProvider(key.installId));
      return Future.value();
    }
    final s = state;
    final at = s is GenreListFailed ? s.retryAt : null;
    if (s is! GenreListFailed || (at != null && DateTime.now().isBefore(at))) {
      return Future.value();
    }
    _load();
    return runs.settled();
  }
}

final onlineGenreListProvider = NotifierProvider.autoDispose
    .family<OnlineGenreListController, GenreListState, BrowseKey>(
      OnlineGenreListController.new,
    );
