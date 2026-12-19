import 'package:logging/logging.dart';

import '../../../database/tables.dart';
import '../logs/plugin_run_log.dart';
import '../store/plugin_files.dart';
import '../store/plugin_row_types.dart';
import '../store/plugin_rows.dart';

final _log = Logger('plugin_sweep');

/// What a live plugin with a missing package folder needs.
enum RestoreAction {
  /// Repository or link origin: the package can be downloaded again.
  download,

  /// File origin (or an origin that cannot be read): only the user can pick
  /// the file again.
  pickFile,
}

/// What a live plugin with a missing folder needs, from where it came from.
RestoreAction restoreActionOf(PluginRow row) {
  final origin = row.originKind;
  return origin == PluginOrigin.repo || origin == PluginOrigin.link
      ? RestoreAction.download
      : RestoreAction.pickFile;
}

/// A live plugin whose package folder is gone (a restored backup, a cleared
/// cache, a failed write). The row and its config are intact; the plugin
/// cannot run until the package is back.
class RestoreCandidate {
  const RestoreCandidate(this.row, this.action);

  final PluginRow row;
  final RestoreAction action;

  String get installId => row.installId;
}

/// The first job of the write queue: delete folders nothing points to, then
/// list the live rows whose folder is missing. Reinstalling them is the
/// restore hook's work (it runs after this job, one queue job per plugin).
class PluginSweeper {
  PluginSweeper(this._rows, this._files, {required this._logs});

  final PluginRows _rows;
  final PluginFiles _files;
  final PluginRunLog _logs;

  /// Deletes every package folder in [files] not listed in [keepFolders] (when
  /// [keepFolders] is non-null) and deletes run logs in [logs] for ids not in
  /// [liveIds]. Never throws.
  ///
  /// Shared by startup [sweep] (passing live DB sets) and refused-database
  /// reset (passing empty sets after deleting the database).
  static Future<int> sweepUnreferenced(
    PluginFiles files,
    PluginRunLog logs, {
    Set<String>? keepFolders = const {},
    Set<String> liveIds = const {},
  }) async {
    var deleted = 0;
    if (keepFolders != null) {
      try {
        for (final folder in await files.listFolders()) {
          if (keepFolders.contains(folder.key)) continue;
          if (await files.deleteFolder(folder.installId, folder.packageDir)) {
            deleted++;
          }
        }
      } on Object catch (error) {
        _log.warning('Plugin folder sweep stopped: ${error.runtimeType}');
      }
      if (deleted > 0) _log.info('Plugin sweep deleted $deleted folders');
    }
    // Run logs of plugins that are gone (a remove that crashed before the
    // delete, a restored backup, or a database reset); needs only live ids.
    final cleared = await logs.deleteOrphans(liveIds);
    if (cleared > 0) _log.info('Plugin sweep deleted $cleared run logs');
    return deleted;
  }

  /// Deletes every package folder that no live row points to: the folder of
  /// a removed plugin, an older version left by a crash, a half-written
  /// install. It must run before any install, since a folder written but not
  /// yet recorded looks unreferenced; the queue guarantees that. Also deletes
  /// the run log files of ids that are not live plugins. Returns how
  /// many folders were deleted. Never throws; when the live rows cannot be
  /// read nothing is deleted.
  Future<int> sweep() async {
    final Set<String> liveIds;
    try {
      liveIds = {for (final row in await _rows.live()) row.installId};
    } on Object catch (error) {
      _log.warning('Plugin sweep skipped: ${error.runtimeType}');
      return 0;
    }
    Set<String>? keep;
    try {
      keep = await _rows.livePackageFolders();
    } on Object catch (error) {
      _log.warning('Plugin folder sweep stopped: ${error.runtimeType}');
    }
    return sweepUnreferenced(
      _files,
      _logs,
      keepFolders: keep,
      liveIds: liveIds,
    );
  }

  /// The live rows whose folder is missing or has no `plugin.json`, with what
  /// each needs. Null when the rows or folders cannot be read: a failed scan
  /// is not "nothing is missing".
  Future<List<RestoreCandidate>?> findMissing() async {
    try {
      final candidates = <RestoreCandidate>[];
      for (final row in await _rows.live()) {
        if (await _files.exists(row)) continue;
        candidates.add(RestoreCandidate(row, restoreActionOf(row)));
      }
      return candidates;
    } on Object catch (error) {
      _log.warning('Restore scan failed: ${error.runtimeType}');
      return null;
    }
  }
}
