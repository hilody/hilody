import 'package:logging/logging.dart';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../domain/install/held_package.dart';
import '../../domain/install/install_result.dart';
import '../../domain/install/prepare_result.dart';
import '../repos/catalog_cache.dart';
import '../store/plugin_repo_rows.dart';
import '../store/plugin_rows.dart';
import 'held_packages.dart';
import 'installer.dart';
import 'plugin_activity.dart';
import 'update_candidates.dart';
import 'update_downloads.dart';

final _log = Logger('plugin_update');

const _cancelled = InstallPrepareFailed(PrepareCancelled());

/// Updates one installed repository plugin without asking, as far as the
/// rules allow: it downloads nothing for an update the catalog already shows
/// as adding hosts, and installs nothing a downloaded package would add hosts
/// to. Those come back for the user to review.
class PluginUpdater {
  PluginUpdater({
    required this._rows,
    required this._repoRows,
    required this._catalogs,
    required this._held,
    required this._installer,
    required this._activity,
    required this._downloads,
  });

  final PluginRows _rows;
  final PluginRepoRows _repoRows;
  final CatalogCache _catalogs;
  final HeldPackages _held;
  final PluginInstaller _installer;
  final PluginActivity _activity;
  final UpdateDownloads _downloads;

  final _running = <String, Future<InstallResult>>{};

  /// Updates [installId] from its repository. [keepForReview] keeps a
  /// downloaded package that needs review held (the screen opens "Cần xem"
  /// with its token); update all drops it. A call made while one runs for the
  /// same plugin shares it; a cancelled one is not shared. Never throws.
  Future<InstallResult> update(String installId, {bool keepForReview = true}) {
    final running = _running[installId];
    if (running != null) return running;
    late final Future<InstallResult> run;
    run = _activity
        .track(
          installId,
          () => _downloads.track<InstallResult>(installId, (cancel) {
            cancel.listen(() {
              _running.remove(installId);
            });
            return _update(installId, keepForReview, cancel);
          }, cancelled: _cancelled),
        )
        .whenComplete(() {
          if (identical(_running[installId], run)) _running.remove(installId);
        });
    return _running[installId] = run;
  }

  Future<InstallResult> _update(
    String installId,
    bool keepForReview,
    CancelToken cancel,
  ) async {
    try {
      final row = await _rows.liveById(installId);
      if (row == null) return const InstallRefused(InstallFailure.pluginGone);
      final repo = row.repoUrl == null
          ? null
          : await _repoRows.byUrl(row.repoUrl!);
      final found = resolveUpdate(row, repo, _catalogs);
      final update = found.update;
      if (update == null) return InstallRefused(found.failure!);
      if (update.kindRefused) {
        return const InstallRefused(InstallFailure.kindChange);
      }
      // Nothing is downloaded for an update that already needs review.
      if (update.needsReview) {
        return const InstallRefused(InstallFailure.needsReview);
      }
      // Before the operation exists, so a cancelled run never binds to the
      // progress of the next one.
      if (cancel.isCancelled) return _cancelled;
      final op = _held.prepareFromRepo(update.repo.id, update.entry.slug);
      final unlisten = cancel.listen(op.cancel);
      final Result<HeldPackage, PrepareFailure> prepared;
      try {
        prepared = await _downloads.follow(installId, op.progress, op.result);
      } finally {
        unlisten();
      }
      final HeldPackage held;
      switch (prepared) {
        case Err(:final error):
          return InstallPrepareFailed(error);
        case Ok(:final value):
          held = value;
      }
      var keep = false;
      try {
        if (cancel.isCancelled) return _cancelled;
        if (held.review is ProblemsReview) {
          return InstallRefused(
            failureOfProblems(held.review as ProblemsReview),
          );
        }
        final result = await _installer.install(
          held.token,
          options: const InstallOptions(silentOnly: true),
        );
        if (result is InstallNeedsReview) {
          _activity.flagReview(installId);
          keep = keepForReview;
          // The dropped package must not live on in the result.
          if (!keep) return const InstallRefused(InstallFailure.needsReview);
        } else if (result case InstallRefused(
          failure: InstallFailure.needsReview,
        )) {
          _activity.flagReview(installId);
        }
        return result;
      } finally {
        // An unused token must not stay in the 2-slot store.
        if (!keep) _held.discard(held.token);
      }
    } on Object catch (error) {
      _log.warning('Update failed: ${error.runtimeType}');
      return const InstallRefused(InstallFailure.unexpected);
    }
  }
}
