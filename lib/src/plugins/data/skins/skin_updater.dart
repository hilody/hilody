import 'package:logging/logging.dart';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../domain/install/install_result.dart';
import '../../domain/install/prepare_result.dart';
import '../../domain/skins/skin_install_result.dart';
import '../install/update_downloads.dart';
import '../repos/catalog_cache.dart';
import '../store/plugin_repo_rows.dart';
import 'skin_activity.dart';
import 'skin_held_packages.dart';
import 'skin_installer.dart';
import 'skin_rows.dart';
import 'skin_update_candidates.dart';

final _log = Logger('skin_update');

const _cancelled = SkinInstallPrepareFailed(PrepareCancelled());

/// Updates one installed repository skin silently (skins carry no hosts or
/// permissions). Always discards unconsumed tokens in `finally` (audit 10-04)
/// and refuses if removed during download (never turns into a fresh install).
class SkinUpdater {
  SkinUpdater({
    required this._rows,
    required this._repoRows,
    required this._catalogs,
    required this._held,
    required this._installer,
    required this._activity,
    required this._downloads,
  });

  final SkinRows _rows;
  final PluginRepoRows _repoRows;
  final CatalogCache _catalogs;
  final SkinHeldPackages _held;
  final SkinInstaller _installer;
  final SkinActivity _activity;
  final UpdateDownloads _downloads;

  final _running = <String, Future<SkinInstallResult>>{};

  /// Updates [installId] from its repository. Concurrent calls for the same id
  /// share one run; a cancelled one is not shared. Never throws.
  Future<SkinInstallResult> update(String installId) {
    final running = _running[installId];
    if (running != null) return running;
    late final Future<SkinInstallResult> run;
    run = _activity
        .track(
          installId,
          () => _downloads.track<SkinInstallResult>(installId, (cancel) {
            cancel.listen(() {
              _running.remove(installId);
            });
            return _update(installId, cancel);
          }, cancelled: _cancelled),
        )
        .whenComplete(() {
          if (identical(_running[installId], run)) _running.remove(installId);
        });
    return _running[installId] = run;
  }

  Future<SkinInstallResult> _update(
    String installId,
    CancelToken cancel,
  ) async {
    try {
      final row = await _rows.liveById(installId);
      if (row == null) {
        return const SkinInstallRefused(InstallFailure.pluginGone);
      }
      final repo = row.repoUrl == null
          ? null
          : await _repoRows.byUrl(row.repoUrl!);
      final found = resolveSkinUpdate(row, repo, _catalogs);
      final update = found.update;
      if (update == null) return SkinInstallRefused(found.failure!);

      final generation = skinRowGenerationOf(row);
      // Before the operation exists, so a cancelled run never binds to the
      // progress of the next one.
      if (cancel.isCancelled) return _cancelled;
      final op = _held.prepareFromRepo(
        update.repo.id,
        update.entry.id,
        expectedGeneration: generation,
      );
      final unlisten = cancel.listen(op.cancel.cancel);
      final Result<HeldSkinPackage, PrepareFailure> prepared;
      try {
        prepared = await _downloads.follow(installId, op.progress, op.result);
      } finally {
        unlisten();
      }
      final HeldSkinPackage held;
      switch (prepared) {
        case Err(:final error):
          return SkinInstallPrepareFailed(error);
        case Ok(:final value):
          held = value;
      }
      try {
        if (cancel.isCancelled) return _cancelled;
        if (held.hasProblems) {
          return refusalOfSkinProblems(held.problems);
        }
        return await _installer.install(
          held.token,
          options: SkinInstallOptions(silentOnly: true, expectId: installId),
        );
      } finally {
        // Always discard any unconsumed token so the 2-slot store never leaks
        // (audit 10-04).
        if (_held.peek(held.token) != null) _held.discard(held.token);
      }
    } on Object catch (error) {
      _log.warning('Skin update failed: ${error.runtimeType}');
      return const SkinInstallRefused(InstallFailure.unexpected);
    }
  }
}

/// Updates every eligible repository skin one by one. Uses [findSkinUpdates]
/// directly so incompatible / unsupported-part entries are excluded identically
/// across providers and update-all (audit 10-03).
class SkinUpdateAll {
  SkinUpdateAll({
    required this._rows,
    required this._repoRows,
    required this._catalogs,
    required this._updater,
    required this._activity,
  });

  final SkinRows _rows;
  final PluginRepoRows _repoRows;
  final CatalogCache _catalogs;
  final SkinUpdater _updater;
  final SkinActivity _activity;

  Future<SkinUpdateAllState>? _run;

  /// Runs the update-all pass, or joins an active run. [onStart] and [onDone]
  /// follow each skin of the run this call starts. Never throws.
  Future<SkinUpdateAllState> run({
    void Function(String installId)? onStart,
    void Function(String installId, SkinInstallResult result)? onDone,
  }) => _run ??= _runAll(onStart, onDone).whenComplete(() {
    _run = null;
  });

  Future<SkinUpdateAllState> _runAll(
    void Function(String installId)? onStart,
    void Function(String installId, SkinInstallResult result)? onDone,
  ) async {
    var state = const SkinUpdateAllState(running: true);
    try {
      final updates = findSkinUpdates(
        live: await _rows.live(),
        repos: await _repoRows.all(),
        catalogs: _catalogs,
      );
      state = SkinUpdateAllState(running: true, total: updates.length);
      _activity.setUpdateAll(state);
      for (final update in updates) {
        final id = update.row.installId;
        final name = _rows.manifestOf(update.row)?.name ?? update.entry.name;
        onStart?.call(id);
        final result = await _updater.update(id);
        onDone?.call(id, result);
        state = SkinUpdateAllState(
          running: true,
          done: state.done + 1,
          total: state.total,
          outcomes: [...state.outcomes, SkinUpdateOutcome(id, name, result)],
        );
        _activity.setUpdateAll(state);
      }
    } on Object catch (error) {
      _log.warning('Skin update all stopped: ${error.runtimeType}');
    }
    state = SkinUpdateAllState(
      done: state.done,
      total: state.total,
      outcomes: state.outcomes,
    );
    _activity.setUpdateAll(state);
    return state;
  }
}
