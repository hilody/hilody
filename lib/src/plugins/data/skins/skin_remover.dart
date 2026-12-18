import 'package:logging/logging.dart';

import '../install/remover.dart' show RemoveResult;
import '../install/write_queue.dart';
import 'skin_activity.dart';
import 'skin_files.dart';
import 'skin_rows.dart';

final _log = Logger('skin_remove');

/// Removes an installed skin on the serial write queue: tombstones the DB row
/// (clearing `package_dir`), deletes the folder (leaving failed deletes to the
/// next sweep), and clears in-memory activity.
class SkinRemover {
  SkinRemover({
    required this._queue,
    required this._rows,
    required this._files,
    required this._activity,
  });

  final PluginWriteQueue _queue;
  final SkinRows _rows;
  final SkinFiles _files;
  final SkinActivity _activity;

  /// Never throws.
  Future<RemoveResult> remove(String installId) => _queue.run<RemoveResult>(
    () => _files.withLock(() async {
      final (removal, dir) = await _rows.remove(installId);
      if (dir != null) await _files.deleteFolder(installId, dir);
      _activity.clearFor(installId);
      return switch (removal) {
        SkinRemoval.removed => RemoveResult.removed,
        SkinRemoval.alreadyRemoved => RemoveResult.alreadyRemoved,
        SkinRemoval.missing => RemoveResult.missing,
      };
    }),
    key: 'skin-remove:$installId',
    onError: (error, _) {
      _log.warning('Skin remove failed: ${error.runtimeType}');
      return RemoveResult.failed;
    },
  );
}
