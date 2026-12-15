import 'dart:async';

import '../../../plugins/data/run/run_cancel.dart';
import '../../data/run/online_browse_client.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/online_detail.dart';
import '../../domain/failure/online_failure.dart';
import '../browse/paged_runs.dart';
import '../search/online_search_state.dart'
    show PagingFailed, PagingIdle, PagingLoading;
import 'detail_call.dart';
import 'detail_key.dart';
import 'detail_paging.dart';
import 'detail_state.dart';

/// The loads of one detail page: the first page, then the `next` pages, one
/// run at a time (the run core is [PagedRuns]). A newer load drops the answer
/// of an older one; a covered page owes its loads until [resume].
class DetailLoader {
  DetailLoader({
    required this.client,
    required this.scripts,
    required this.key,
    required this.readState,
    required this.writeState,
    required this.isMounted,
  }) {
    _runs = PagedRuns<DetailRead>(
      logName: 'online.detail',
      call: _call,
      nextToken: _nextToken,
      canRunNext: () => readState() is DetailLoaded,
      apply: _apply,
      isMounted: isMounted,
    );
  }

  final OnlineBrowseClient client;
  final DeclaredScripts scripts;
  final DetailKey key;
  final DetailState Function() readState;
  final void Function(DetailState) writeState;
  final bool Function() isMounted;

  late final PagedRuns<DetailRead> _runs;

  void loadFirst() {
    writeState(const DetailLoading());
    _runs.start(PagedLoad.first);
  }

  /// The next page of the loaded rows; [s] says the page is idle or failed.
  void loadNext(DetailLoaded s) {
    writeState(s.copyWith(paging: const PagingLoading()));
    _runs.start(PagedLoad.next);
  }

  /// A future that completes when the load just started settles (at once
  /// when it waits for the page to be seen again).
  Future<void> settled() => _runs.settled();

  void pause() => _runs.pause();

  /// The page is seen again: runs what was asked while it was covered.
  void resume() => _runs.resume();

  void dispose() => _runs.dispose();

  String? _nextToken() {
    final shown = readState();
    return shown is DetailLoaded ? shown.next : null;
  }

  Future<OnlineResult<DetailRead>> _call(String? next, RunCancel cancel) =>
      detailRun(
        client,
        scripts,
        key.kind,
        key.id,
        next: next,
        albumTitle: switch (readState()) {
          DetailLoaded(:final header) => header.title,
          _ => null,
        },
        cancel: cancel,
      );

  void _apply(PagedLoad kind, OnlineResult<DetailRead> result) {
    final now = DateTime.now();
    if (kind == PagedLoad.first) {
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
}

/// Whether the failure of a later page is the user's to fix in settings.
bool pagingFailedFor(DetailLoaded s, bool Function(OnlineFailure) test) {
  final p = s.paging;
  return p is PagingFailed && test(p.failure);
}
