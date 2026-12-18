import 'package:logging/logging.dart';

import '../../domain/install/install_result.dart';
import '../../domain/install/install_rules.dart';
import '../../domain/skins/skin_install_result.dart';
import '../../domain/skins/skin_package.dart';
import 'skin_files.dart';
import 'skin_rows.dart';

final _log = Logger('skin_install');

/// Writes a skin package to disk and records it in the database.
///
/// Order: write and flush new folder -> DB transaction -> delete old folder.
/// A failed transaction deletes the new folder so the DB never points at a
/// missing or half-written folder.
class SkinWriter {
  SkinWriter({required this._rows, required this._files});

  final SkinRows _rows;
  final SkinFiles _files;

  /// Runs [action] while holding the cross-process skin storage lock.
  Future<T> withLock<T>(Future<T> Function() action) => _files.withLock(action);

  Future<SkinInstallResult> write({
    required String installId,
    required SkinPackage package,
    required SkinSource source,
    required InstallMode mode,
  }) => _files.withLock(() async {
    final String dir;
    try {
      dir = await _files.write(installId, package);
    } on Object catch (error) {
      _log.warning('Writing a skin folder failed: ${error.runtimeType}');
      return const SkinInstallRefused(InstallFailure.diskFailed);
    }
    final draft = SkinDraft.fromPackage(package, packageDir: dir);
    try {
      if (mode == InstallMode.install) {
        final (write, _) = await _rows.installOrRevive(
          installId,
          draft,
          source,
        );
        if (write == SkinInstallWrite.alreadyLive) {
          await _files.deleteFolder(installId, dir);
          return const SkinInstallRefused(InstallFailure.reviewStale);
        }
        return SkinInstalled(
          installId,
          write == SkinInstallWrite.revived
              ? InstallOutcome.revived
              : InstallOutcome.installed,
        );
      }
      final switched = await _rows.switchPackage(installId, draft);
      if (switched == null) {
        await _files.deleteFolder(installId, dir);
        return const SkinInstallRefused(InstallFailure.pluginGone);
      }
      final old = switched.old.packageDir;
      if (old != null && old != dir) await _files.deleteFolder(installId, old);
      return SkinInstalled(
        installId,
        mode == InstallMode.update
            ? InstallOutcome.updated
            : InstallOutcome.repaired,
      );
    } on Object catch (error) {
      _log.warning('Recording a skin failed: ${error.runtimeType}');
      await _files.deleteFolder(installId, dir);
      return const SkinInstallRefused(InstallFailure.databaseFailed);
    }
  });
}
