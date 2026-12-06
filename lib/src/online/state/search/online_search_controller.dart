import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../plugins/data/run/run_cancel.dart';
import '../../data/run/streaming_run_client.dart';
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/failure/online_failure.dart';
import '../online_data_providers.dart';
import 'online_search_state.dart';
import 'search_apply.dart';
import 'search_lifecycle.dart';

typedef SearchKey = ({String installId, String query});

/// A search narrowed by one of the plugin's filters (one chip).
typedef FilteredSearchKey = ({SearchKey search, String filter});

final _log = Logger('online.search');

/// One search of one source. Never logs the query or what came back.
///
/// Every load cancels the one before it, so a late answer is dropped. With
/// no visible listener the load is cancelled and rerun when seen again.
class OnlineSearchController extends Notifier<OnlineSearchView> {
  OnlineSearchController(this.key, [this.filter]);

  final SearchKey key;

  /// The plugin filter this controller answers (a chip), null = unfiltered.
  final String? filter;
  late StreamingRunClient _client;
  int _gen = 0;
  RunCancel? _cancel;
  late final _life = SearchLifecycle(() => ref.keepAlive());
  int _pluginRetries = 0;

  @override
  OnlineSearchView build() {
    assert(
      key.query.trim().isNotEmpty && key.query.runes.length <= maxQueryRunes,
      'the route validates the query',
    );
    _client = ref.read(streamingRunClientProvider);
    ref.onDispose(() {
      _life.dispose();
      _abort();
    });
    ref.onCancel(_onCancel);
    ref.onResume(_onResume);
    _run(null, SearchLoad.first, _applyFirst);
    return const SearchLoading();
  }

  /// Retries the first page, or the page that failed below the rows.
  void retry() {
    final s = state;
    final now = DateTime.now();
    if (s is SearchFailed) {
      if (_waiting(s.retryAt, now)) return;
      _loadFirst();
    } else if (s is SearchResults) {
      final p = s.paging;
      if (p is PagingFailed && !_waiting(p.retryAt, now)) _loadNext(s);
    }
  }

  bool _waiting(DateTime? retryAt, DateTime now) =>
      retryAt != null && now.isBefore(retryAt);

  void loadMore() {
    final s = state;
    if (s is SearchResults && s.next != null && s.paging is PagingIdle) {
      _loadNext(s);
    }
  }

  /// Required fields are filled: a needs-config failure may work now.
  void onConfigReady() => _retryConfigFailure();

  /// The user changed the source's settings (the caller debounces).
  void onConfigChanged() => _retryConfigFailure();

  static const _configKinds = {
    OnlineFailureKind.needsConfig,
    OnlineFailureKind.authRequired,
    OnlineFailureKind.authFailed,
  };

  /// A first page or a later page that failed for a setting tries again:
  /// the first page from the start, a later page with its own token (the
  /// rows stay).
  void _retryConfigFailure() {
    final s = state;
    if (s is SearchFailed && _configKinds.contains(s.failure.kind)) {
      _loadFirst();
    } else if (s is SearchResults && s.next != null) {
      final paging = s.paging;
      if (paging is PagingFailed &&
          _configKinds.contains(paging.failure.kind)) {
        _loadNext(s);
      }
    }
  }

  void _loadFirst() {
    _pluginRetries = 0;
    _setView(const SearchLoading());
    _run(null, SearchLoad.first, _applyFirst);
  }

  void _loadNext(SearchResults s) {
    _pluginRetries = 0;
    _setView(s.withPaging(const PagingLoading()));
    _run(s.next, SearchLoad.next, _applyNext);
  }

  /// Cancels the load in flight and invalidates its answer.
  void _abort() {
    _gen++;
    _cancel?.cancel();
    _cancel = null;
  }

  Future<void> _run(
    String? next,
    SearchLoad kind,
    void Function(OnlineResult<PageRead>, String?) apply,
  ) async {
    _abort();
    final cancel = _cancel = RunCancel();
    final gen = _gen;
    _life.inFlight = kind;
    OnlineResult<PageRead> result;
    try {
      result = await _client.search(
        key.installId,
        key.query,
        next: next,
        filter: filter,
        cancel: cancel,
      );
    } on Object catch (e, st) {
      // The type only: the message of an argument error may hold the query.
      _log.severe('search crashed: ${e.runtimeType}', null, st);
      result = const OnlineFailed(OnlineFailure(OnlineFailureKind.internal));
    }
    if (gen != _gen || !ref.mounted) return;
    if (result case OnlineFailed(:final failure)
        when failure.kind == OnlineFailureKind.pluginChanged &&
            _pluginRetries < 1) {
      // The plugin was updated under the run: one silent retry.
      _pluginRetries++;
      _run(next, kind, apply);
      return;
    }
    _life.inFlight = SearchLoad.none;
    apply(result, next);
  }

  void _applyFirst(OnlineResult<PageRead> result, String? _) {
    final view = viewAfterFirst(
      result,
      DateTime.now(),
      oneKind: filter != null,
    );
    if (view != null) _setView(view);
  }

  void _applyNext(OnlineResult<PageRead> result, String? _) {
    final s = state;
    if (s is! SearchResults) return;
    final view = viewAfterNext(s, result, DateTime.now());
    if (view != null) _setView(view);
  }

  void _setView(OnlineSearchView view) {
    state = view;
    if (view is SearchResults || view is SearchEmpty) {
      _life.hold();
    } else {
      _life.release();
    }
  }

  // Life-cycle callbacks may not read or write the state: they only touch
  // the helper, and the reload is scheduled for after the callback.
  void _onCancel() {
    _life.cancelled();
    _abort();
  }

  void _onResume() {
    final kind = _life.resumed();
    scheduleMicrotask(() {
      if (!ref.mounted) return;
      if (!_life.visible) {
        _life.keepInterrupted(kind);
        return;
      }
      final s = state;
      // The timer may have dropped the hold while the page was covered.
      if (s is SearchResults || s is SearchEmpty) _life.hold();
      if (kind == SearchLoad.first) {
        _loadFirst();
      } else if (kind == SearchLoad.next &&
          s is SearchResults &&
          s.paging is PagingLoading) {
        _loadNext(s);
      }
    });
  }
}

final onlineSourceSearchProvider = NotifierProvider.autoDispose
    .family<OnlineSearchController, OnlineSearchView, SearchKey>(
      OnlineSearchController.new,
    );

/// One controller per chip: a late answer of another chip can only land in
/// that chip's own state.
final onlineFilteredSearchProvider = NotifierProvider.autoDispose
    .family<OnlineSearchController, OnlineSearchView, FilteredSearchKey>(
      (k) => OnlineSearchController(k.search, k.filter),
    );

/// The provider of the unfiltered answer ([filter] null) or of one chip.
NotifierProvider<OnlineSearchController, OnlineSearchView> searchProviderFor(
  SearchKey key, [
  String? filter,
]) => filter == null
    ? onlineSourceSearchProvider(key)
    : onlineFilteredSearchProvider((search: key, filter: filter));
