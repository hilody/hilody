import 'dart:async';

import 'package:logging/logging.dart';

import '../../../plugins/data/run/run_cancel.dart';
import '../../data/run/online_browse_client.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart';
import '../../domain/failure/online_failure.dart';
import '../search/online_search_state.dart'
    show PagingFailed, PagingIdle, PagingLoading;
import 'detail_key.dart';
import 'detail_paging.dart';
import 'detail_state.dart';

final _log = Logger('online.detail');

/// Which load a covered page owes.
enum _Owed { none, first, next }

/// The loads of one detail page: the first page, then the `next` pages, one
/// run at a time. A newer load drops the answer of an older one.
///
/// While paused (the page is covered) no new run starts; the run in flight
/// finishes, and what was asked meanwhile runs on [resume]. [pause] only
/// flips a flag, so Riverpod's life-cycle callbacks may call it.
class DetailLoader {
  DetailLoader({
    required this.client,
    required this.scripts,
    required this.key,
    required this.readState,
    required this.writeState,
    required this.isMounted,
  });

  final OnlineBrowseClient client;
  final DeclaredScripts scripts;
  final DetailKey key;
  final DetailState Function() readState;
  final void Function(DetailState) writeState;
  final bool Function() isMounted;

  RunCancel? _cancel;
  int _gen = 0;
  int _pluginRetries = 0;
  bool _paused = false;
  bool _disposed = false;
  _Owed _owed = _Owed.none;
  final _waiters = <Completer<void>>[];

  void loadFirst() {
    _pluginRetries = 0;
    writeState(const DetailLoading());
    _start(_Owed.first);
  }

  /// The next page of the loaded rows; [s] says the page is idle or failed.
  void loadNext(DetailLoaded s) {
    _pluginRetries = 0;
    writeState(s.copyWith(paging: const PagingLoading()));
    _start(_Owed.next);
  }

  /// A future that completes when the load just started settles (at once
  /// when it waits for the page to be seen again).
  Future<void> settled() {
    if (_owed != _Owed.none) return Future.value();
    final done = Completer<void>();
    _waiters.add(done);
    return done.future;
  }

  void pause() => _paused = true;

  /// The page is seen again: runs what was asked while it was covered.
  void resume() {
    _paused = false;
    scheduleMicrotask(() {
      if (_disposed || !isMounted() || _paused || _owed == _Owed.none) return;
      final kind = _owed;
      if (kind == _Owed.next && readState() is! DetailLoaded) return;
      _owed = _Owed.none;
      unawaited(_launch(kind));
    });
  }

  void dispose() {
    _disposed = true;
    _owed = _Owed.none;
    _gen++;
    _cancel?.cancel();
    _cancel = null;
    _settle();
  }

  void _start(_Owed kind) {
    if (_disposed) return;
    _gen++;
    _cancel?.cancel();
    _cancel = null;
    if (_paused) {
      _owed = kind;
      return;
    }
    _owed = _Owed.none;
    unawaited(_launch(kind));
  }

  Future<void> _launch(_Owed kind) async {
    final cancel = _cancel = RunCancel();
    final gen = _gen;
    final shown = readState();
    final next = kind == _Owed.next && shown is DetailLoaded
        ? shown.next
        : null;
    OnlineResult<DetailRead> result;
    try {
      result = await Future.sync(() => _call(next, cancel));
    } on Object catch (e, st) {
      // The type only: a message may hold the id.
      _log.severe('detail crashed: ${e.runtimeType}', null, st);
      result = const OnlineFailed(OnlineFailure(OnlineFailureKind.internal));
    }
    // A newer load owns the page now (and settles its own waiters).
    if (gen != _gen || !isMounted()) return;
    if (result case OnlineFailed(:final failure)
        when failure.kind == OnlineFailureKind.pluginChanged &&
            _pluginRetries < 1) {
      // The plugin was updated under the run: one silent retry.
      _pluginRetries++;
      _start(kind);
      return;
    }
    _apply(kind, result);
    _settle();
  }

  Future<OnlineResult<DetailRead>> _call(String? next, RunCancel cancel) =>
      switch (key.kind) {
        OnlineCardKind.album => client.album(
          scripts,
          key.id,
          next: next,
          cancel: cancel,
        ),
        OnlineCardKind.artist => client.artist(
          scripts,
          key.id,
          next: next,
          cancel: cancel,
        ),
        _ => throw ArgumentError('no detail page for ${key.kind.name}'),
      };

  void _apply(_Owed kind, OnlineResult<DetailRead> result) {
    final now = DateTime.now();
    if (kind == _Owed.first) {
      // Nobody but this class cancels a run, so an abandoned first page
      // would hang the page: show it as a failure instead.
      writeState(
        detailAfterFirst(result, now) ??
            const DetailFailed(OnlineFailure(OnlineFailureKind.internal)),
      );
      return;
    }
    final s = readState();
    if (s is! DetailLoaded) return;
    writeState(
      detailAfterNext(s, result, now) ?? s.copyWith(paging: const PagingIdle()),
    );
  }

  void _settle() {
    final done = [..._waiters];
    _waiters.clear();
    for (final c in done) {
      if (!c.isCompleted) c.complete();
    }
  }
}

/// Whether the failure of a later page is the user's to fix in settings.
bool pagingFailedFor(DetailLoaded s, bool Function(OnlineFailure) test) {
  final p = s.paging;
  return p is PagingFailed && test(p.failure);
}
