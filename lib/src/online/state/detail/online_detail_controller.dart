import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/source_scripts.dart';
import '../../domain/failure/online_failure.dart';
import '../browse/page_config.dart';
import '../browse/tab_results.dart' show isConfigFailure;
import '../online_browse_providers.dart';
import '../search/online_search_state.dart' show PagingFailed, PagingLoading;
import 'detail_key.dart';
import 'detail_loader.dart';
import 'detail_state.dart';

/// An album, playlist or artist page of one install generation. Runs only
/// when the install's scripts are ready and the install row is the one the key was
/// made from; with a required setting missing nothing runs at all. The
/// loads (first page, `next` pages, pause while covered) are [DetailLoader]'s.
class OnlineDetailController extends Notifier<DetailState> {
  OnlineDetailController(this.key);

  final DetailKey key;

  DetailLoader? _loader;

  /// True while [build] runs: the state cannot be read or written yet.
  bool _building = false;
  DetailState _initial = const DetailLoading();
  bool _started = false;

  /// The settings could not be read: a retry reads them again.
  bool _unreadable = false;

  String get _installId => key.browse.installId;

  @override
  DetailState build() {
    final scripts = ref.watch(onlineSourceScriptsProvider(_installId));
    final row = ref.watch(installedPluginProvider(_installId)).value;
    if (scripts is! SourceReady ||
        row == null ||
        row.installedAt != key.browse.installedAt ||
        row.packageSha256 != key.browse.packageSha256) {
      return const DetailLoading();
    }
    final loader = _loader = DetailLoader(
      client: ref.read(onlineBrowseClientProvider),
      scripts: scripts.scripts,
      key: key,
      readState: () => _current,
      writeState: _write,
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
      loader.dispose();
      _loader = null;
    });
    // Life-cycle callbacks never touch the state.
    ref.onCancel(loader.pause);
    ref.onResume(loader.resume);
    ref.listen(pluginConfigStatusProvider(_installId), (_, s) {
      config.update(s);
    });
    _building = true;
    _initial = const DetailLoading();
    _started = false;
    _unreadable = false;
    try {
      config.update(ref.read(pluginConfigStatusProvider(_installId)));
    } finally {
      _building = false;
    }
    return _initial;
  }

  DetailState get _current => _building ? _initial : state;

  void _write(DetailState next) {
    if (_building) {
      _initial = next;
    } else if (ref.mounted) {
      state = next;
    }
  }

  void _onMissing(List<String> titles) {
    if (_started && _current is! DetailNeedsConfig) return;
    _write(DetailNeedsConfig(titles));
  }

  void _onUnreadable() {
    if (_current is! DetailLoading) return;
    _unreadable = true;
    _write(const DetailFailed(OnlineFailure(OnlineFailureKind.internal)));
  }

  void _onReady() {
    final s = _current;
    if (_unreadable) {
      _unreadable = false;
      _started = true;
      _loader?.loadFirst();
    } else if (!_started && (s is DetailLoading || s is DetailNeedsConfig)) {
      _started = true;
      _loader?.loadFirst();
    } else if (s is DetailNeedsConfig) {
      _loader?.loadFirst();
    } else {
      _retryConfigFailure();
    }
  }

  /// A failure the settings may have fixed tries again.
  void _retryConfigFailure() {
    final s = _current;
    if (s is DetailFailed && isConfigFailure(s.failure)) {
      _loader?.loadFirst();
    } else if (s is DetailLoaded && pagingFailedFor(s, isConfigFailure)) {
      _loader?.loadNext(s);
    }
  }

  /// The end of the rows is near: loads the next page when there is one and
  /// nothing runs or failed there (a failed page waits for [retry]).
  void loadMore() {
    final s = state;
    if (s is! DetailLoaded || s.next == null) return;
    if (s.paging is PagingLoading || s.paging is PagingFailed) return;
    _loader?.loadNext(s);
  }

  /// Tries again what failed (the first page or a later one). Waits for the
  /// end of a rate limit. The future always completes: when that run ends,
  /// at once when nothing starts, and when the page is disposed.
  Future<void> retry() {
    final loader = _loader;
    final s = state;
    if (loader == null) return Future.value();
    if (_unreadable) {
      ref.invalidate(pluginConfigStatusProvider(_installId));
      return Future.value();
    }
    final now = DateTime.now();
    bool waiting(DateTime? at) => at != null && now.isBefore(at);
    if (s is DetailFailed && !waiting(s.retryAt)) {
      loader.loadFirst();
    } else if (s is DetailLoaded) {
      final p = s.paging;
      if (p is! PagingFailed || waiting(p.retryAt)) return Future.value();
      loader.loadNext(s);
    } else {
      return Future.value();
    }
    return loader.settled();
  }
}

final onlineDetailProvider = NotifierProvider.autoDispose
    .family<OnlineDetailController, DetailState, DetailKey>(
      OnlineDetailController.new,
    );
