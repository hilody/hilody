import 'package:logging/logging.dart';

import '../../../database/tables.dart';
import '../../domain/skins/skin_install_rules.dart';
import '../install/sweep_and_restore.dart' show RestoreAction;
import 'skin_files.dart';
import 'skin_rows.dart';

final _log = Logger('skin_sweep');

/// What a live skin with a missing folder needs.
RestoreAction skinRestoreActionOf(SkinRow row) =>
    row.originKind == SkinOrigin.repo
    ? RestoreAction.download
    : RestoreAction.pickFile;

/// A live skin whose package folder is missing on disk (for example after a
/// cloud backup restore).
class SkinRestoreCandidate {
  const SkinRestoreCandidate(this.row, this.action);

  final SkinRow row;
  final RestoreAction action;

  String get installId => row.installId;
}

/// First job of the skin write queue: finds live rows whose folder is missing
/// and deletes orphan folders under `<data>/skins/`.
class SkinSweeper {
  SkinSweeper(this._rows, this._files);

  final SkinRows _rows;
  final SkinFiles _files;

  /// Deletes every skin package folder in [files] not listed in [keep] and
  /// prunes verified-empty install parents under the cross-process lock.
  /// Never throws.
  ///
  /// Shared by startup [sweep] (passing live DB folders) and refused-database
  /// reset (passing an empty keep set after deleting the database).
  static Future<int> sweepUnreferenced(
    SkinFiles files, {
    Set<String> keep = const {},
  }) async {
    try {
      return await files.withLock(() => _sweepLocked(files, keep));
    } on Object catch (error) {
      _log.warning('Skin sweep could not lock storage: ${error.runtimeType}');
      return 0;
    }
  }

  static Future<int> _sweepLocked(SkinFiles files, Set<String> keep) async {
    var deleted = 0;
    try {
      for (final folder in await files.listFolders()) {
        if (keep.contains(folder.key)) continue;
        if (await files.deleteFolder(folder.installId, folder.packageDir)) {
          deleted++;
        }
      }
      await files.pruneEmptyInstallParents();
    } on Object catch (error) {
      _log.warning('Skin folder sweep stopped: ${error.runtimeType}');
    }
    if (deleted > 0) _log.info('Skin sweep deleted $deleted folders');
    return deleted;
  }

  /// Deletes every skin package folder not referenced by a live `skins` row
  /// and prunes verified-empty install parents under the cross-process lock.
  /// Never throws; if live rows cannot be read or the lock cannot be acquired,
  /// deletes nothing.
  Future<int> sweep() async {
    try {
      return await _files.withLock(() async {
        final Set<String> keep;
        try {
          keep = await _rows.livePackageFolders();
        } on Object catch (error) {
          _log.warning('Skin sweep skipped: ${error.runtimeType}');
          return 0;
        }
        return _sweepLocked(_files, keep);
      });
    } on Object catch (error) {
      _log.warning('Skin sweep could not lock storage: ${error.runtimeType}');
      return 0;
    }
  }

  /// Lists live skin rows whose folder is missing or lacks `skin.json`.
  /// Returns null on read error (a failed scan is not "nothing is missing").
  Future<List<SkinRestoreCandidate>?> findMissing() async {
    try {
      return await _files.withLock(() async {
        final candidates = <SkinRestoreCandidate>[];
        for (final row in await _rows.live()) {
          if (await _files.exists(row)) continue;
          candidates.add(SkinRestoreCandidate(row, skinRestoreActionOf(row)));
        }
        return candidates;
      });
    } on Object catch (error) {
      _log.warning('Skin restore scan failed: ${error.runtimeType}');
      return null;
    }
  }
}
