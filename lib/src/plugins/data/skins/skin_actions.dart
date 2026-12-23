import '../install/update_downloads.dart';
import '../install/write_queue.dart';
import '../repos/catalog_cache.dart';
import '../store/plugin_repo_rows.dart';
import 'skin_activity.dart';
import 'skin_files.dart';
import 'skin_held_packages.dart';
import 'skin_installer.dart';
import 'skin_remover.dart';
import 'skin_repairer.dart';
import 'skin_restorer.dart';
import 'skin_rows.dart';
import 'skin_sweeper.dart';
import 'skin_updater.dart';
import 'skin_writer.dart';

/// Bundles every mutating skin action over one write queue and one
/// [SkinActivity] instance.
class SkinActions {
  SkinActions({
    required PluginWriteQueue queue,
    required SkinRows rows,
    required PluginRepoRows repoRows,
    required SkinFiles files,
    required SkinHeldPackages held,
    required UpdateDownloads downloads,
    required CatalogCache catalogs,
    required Future<List<SkinRestoreCandidate>?> startupRestore,
    required Future<List<SkinRestoreCandidate>?> Function() findMissing,
  }) : _findMissing = findMissing {
    activity = SkinActivity()..awaitStartupScan(startupRestore);
    final writer = SkinWriter(rows: rows, files: files);
    installer = SkinInstaller(
      queue: queue,
      rows: rows,
      repoRows: repoRows,
      catalogs: catalogs,
      held: held,
      writer: writer,
      activity: activity,
    );
    updater = SkinUpdater(
      rows: rows,
      repoRows: repoRows,
      catalogs: catalogs,
      held: held,
      installer: installer,
      activity: activity,
      downloads: downloads,
    );
    updateAll = SkinUpdateAll(
      rows: rows,
      repoRows: repoRows,
      catalogs: catalogs,
      updater: updater,
      activity: activity,
    );
    repairer = SkinRepairer(
      rows: rows,
      repoRows: repoRows,
      catalogs: catalogs,
      held: held,
      installer: installer,
    );
    remover = SkinRemover(
      queue: queue,
      rows: rows,
      files: files,
      activity: activity,
    );
    restorer = SkinRestorer(
      startup: startupRestore,
      scan: findMissing,
      repairer: repairer,
      activity: activity,
    );
  }

  final Future<List<SkinRestoreCandidate>?> Function() _findMissing;
  Future<bool>? _scanRetry;

  late final SkinActivity activity;
  late final SkinInstaller installer;
  late final SkinUpdater updater;
  late final SkinUpdateAll updateAll;
  late final SkinRepairer repairer;
  late final SkinRemover remover;
  late final SkinRestorer restorer;

  /// Re-runs the missing-package scan (for example after a failed startup
  /// scan). Returns true when the scan succeeded and cleared the error state.
  Future<bool> retryMissingScan() =>
      _scanRetry ??= _runMissingScan().whenComplete(() {
        _scanRetry = null;
      });

  Future<bool> _runMissingScan() async {
    final candidates = await _findMissing();
    if (candidates == null) {
      activity.setScanFailed();
      return false;
    }
    activity.setMissing(candidates);
    return true;
  }
}
