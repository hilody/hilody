import 'package:logging/logging.dart';

import '../../../foundation/result.dart';
import '../../../platform/domain/document_picker.dart';
import '../../domain/install/install_result.dart';
import '../../domain/skins/skin_install_result.dart';
import '../../domain/skins/skin_install_rules.dart';
import '../repos/catalog_cache.dart';
import '../store/plugin_repo_rows.dart';
import 'skin_held_packages.dart';
import 'skin_installer.dart';
import 'skin_rows.dart';

final _log = Logger('skin_repair');

/// Repairs a skin whose package folder is missing or damaged (and backs
/// restore re-download for repository skins).
///
/// Same version is rewritten only when the zip SHA-256 matches the installed
/// row; a newer version updates cleanly; same version with a different SHA-256
/// is refused as `sameVersion`. File skins can only be repaired by picking a
/// `.zip` via [repairFromFile]. Always discards unconsumed tokens (audit 10-04).
class SkinRepairer {
  SkinRepairer({
    required this._rows,
    required this._repoRows,
    required this._catalogs,
    required this._held,
    required this._installer,
  });

  final SkinRows _rows;
  final PluginRepoRows _repoRows;
  final CatalogCache _catalogs;
  final SkinHeldPackages _held;
  final SkinInstaller _installer;

  /// Repairs repository skin [installId]. Never throws.
  Future<SkinInstallResult> repair(String installId) async {
    try {
      final row = await _rows.liveById(installId);
      if (row == null) {
        return const SkinInstallRefused(InstallFailure.pluginGone);
      }
      if (row.originKind != SkinOrigin.repo) {
        return const SkinInstallRefused(InstallFailure.needsFile);
      }
      final repo = await _repoRows.byUrl(row.repoUrl ?? '');
      if (repo == null) {
        return const SkinInstallRefused(InstallFailure.repoRemoved);
      }
      final entry = _catalogs.skinEntryOf(repo, row.id);
      if (entry == null) {
        return const SkinInstallRefused(InstallFailure.entryGone);
      }
      if (entry.needsNewerApp || !entry.hasSeekbar) {
        return const SkinInstallRefused(InstallFailure.needsNewerApp);
      }
      final generation = skinRowGenerationOf(row);
      return await _finish(
        _held.prepareFromRepo(
          repo.id,
          entry.id,
          expectedGeneration: generation,
        ),
        installId,
      );
    } on Object catch (error) {
      _log.warning('Skin repair failed: ${error.runtimeType}');
      return const SkinInstallRefused(InstallFailure.unexpected);
    }
  }

  /// Repairs file skin [installId] using the picked `.zip` [doc]. Never throws.
  Future<SkinInstallResult> repairFromFile(
    String installId,
    PickedDocument doc,
  ) async {
    try {
      final row = await _rows.liveById(installId);
      if (row == null) {
        return const SkinInstallRefused(InstallFailure.pluginGone);
      }
      final generation = skinRowGenerationOf(row);
      return await _finish(
        _held.prepareFromFile(
          doc,
          expectedInstallId: installId,
          expectedGeneration: generation,
        ),
        installId,
      );
    } on Object catch (error) {
      _log.warning('Skin repair from file failed: ${error.runtimeType}');
      return const SkinInstallRefused(InstallFailure.unexpected);
    }
  }

  Future<SkinInstallResult> _finish(
    SkinPrepareOperation op,
    String installId,
  ) async {
    final HeldSkinPackage held;
    switch (await op.result) {
      case Err(:final error):
        return SkinInstallPrepareFailed(error);
      case Ok(:final value):
        held = value;
    }
    try {
      if (held.hasProblems) {
        return refusalOfSkinProblems(held.problems);
      }
      return await _installer.install(
        held.token,
        options: SkinInstallOptions(
          silentOnly: true,
          allowRepair: true,
          expectId: installId,
        ),
      );
    } finally {
      if (_held.peek(held.token) != null) _held.discard(held.token);
    }
  }
}
