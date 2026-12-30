import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugins/domain/install/repo_results.dart';
import '../plugins/common/plugin_labels.dart';

/// The repository refresh of the catalog stores and the Repositories page: one
/// run at a time, a row while it runs, then a SnackBar from the per-repo
/// results.
mixin RepoRefreshFlow<T extends StatefulWidget> on State<T> {
  int? _refreshingCount;
  Future<void>? _refreshFuture;

  /// The SnackBar after a run in which [ok] repositories succeeded; when none
  /// did, [offline] says that all of them failed on the network.
  String? refreshResultMessage(int ok, {required bool offline});

  /// Runs [run] over [count] repositories; a call during a run joins it. With
  /// a count of 0 no row shows.
  Future<void> runRefresh({
    required int count,
    required Future<List<RepoRefreshResult>> Function() run,
  }) {
    final existing = _refreshFuture;
    if (existing != null) return existing;
    final future = _executeRefresh(count, run);
    _refreshFuture = future;
    return future;
  }

  /// The row above the list while a run is going, else null.
  Widget? refreshingSliver(String Function(int count)? message) {
    final count = _refreshingCount;
    if (count == null || count == 0 || message == null) return null;
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KStoreRefreshingRow(message: message(count)),
          const KGap(KSpace.x3),
        ],
      ),
    );
  }

  Future<void> _executeRefresh(
    int count,
    Future<List<RepoRefreshResult>> Function() run,
  ) async {
    setState(() => _refreshingCount = count);
    final List<RepoRefreshResult> results;
    try {
      results = await run();
    } finally {
      _refreshFuture = null;
      if (mounted) setState(() => _refreshingCount = null);
    }
    if (!mounted || results.isEmpty) return;
    final ok = results.where((r) => r.error == null).length;
    final message = refreshResultMessage(
      ok,
      offline: results.every((r) => isNetworkFailure(r.error?.name)),
    );
    if (message != null) showAppSnackBar(context, message);
  }
}
