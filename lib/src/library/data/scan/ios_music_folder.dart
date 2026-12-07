import 'package:drift/drift.dart' show Variable;
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../foundation/path/posix_path.dart';
import '../../../platform/data/ios_documents.dart';
import '../../domain/scan/folder_paths.dart';
import 'music_folder_writer.dart';

final _log = Logger('library.ios_folder');

/// A stored music folder and where it belongs now.
typedef _Mount = ({int sourceId, String root, String target, bool live});

/// Makes the stored music folder match the app's `Documents` folder
/// ([documentsPath], links resolved) before anything reads it:
/// - iOS can move the app's files to a new path with an update. Folders stored
///   under an older path are moved to the new one, so songs, playlists and the
///   queue stay. Track paths are relative and need no change.
/// - A database without any music folder (new, or the old one was set aside)
///   gets `Documents`.
///
/// One transaction. A failure is logged and never stops the app from starting.
Future<void> prepareIosMusicFolder(
  AppDatabase db,
  Future<String> Function() documentsPath, {
  int Function()? now,
}) async {
  final at = (now ?? () => DateTime.now().millisecondsSinceEpoch)();
  try {
    final documents = await documentsPath();
    await db.transaction(() async {
      final mounts = await _mounts(db, documents);
      if (mounts.isEmpty) {
        await addLocalSource(
          db,
          root: documents,
          name: folderBaseName(documents),
          now: at,
        );
        return;
      }
      if (mounts.every((m) => m.root == m.target)) return;
      // Release logs show warnings only, and this explains a later problem.
      final old = {
        for (final m in mounts)
          if (m.root != m.target) iosContainerId(iosDocumentsOf(m.root)!),
      };
      _log.warning(
        'the app folder moved from ${old.join(', ')} to '
        '${iosContainerId(documents)}; updating the music folder',
      );
      await _move(db, mounts, at);
      await _moveExclusionLabels(db, documents);
    });
  } on Object catch (e, st) {
    _log.warning('could not update the music folder', e, st);
  }
}

String _moved(String path, String documents) {
  if (isPathInside(path, documents)) return path;
  final old = iosDocumentsOf(path);
  return old == null ? path : '$documents${path.substring(old.length)}';
}

Future<List<_Mount>> _mounts(AppDatabase db, String documents) async {
  final rows = await db
      .customSelect(
        'SELECT m.source_id, m.root, s.deleted_at FROM source_mounts m '
        'JOIN sources s ON s.id = m.source_id '
        "WHERE s.kind = '${SourceKind.local}' AND m.root IS NOT NULL "
        // The folder to keep comes first: one in use, then the fullest.
        'ORDER BY s.deleted_at IS NOT NULL, '
        '(SELECT COUNT(*) FROM tracks t WHERE t.source_id = s.id) DESC, s.id',
      )
      .get();
  return [
    for (final r in rows)
      (
        sourceId: r.read<int>('source_id'),
        root: r.read<String>('root'),
        target: _moved(r.read<String>('root'), documents),
        live: r.read<int?>('deleted_at') == null,
      ),
  ];
}

Future<void> _move(AppDatabase db, List<_Mount> mounts, int now) async {
  final taken = <String>{};
  final kept = <_Mount>[];
  // Two stored folders can be the same one under an old and the new path, and
  // a root is unique: the others give theirs up before the first one moves.
  for (final m in mounts) {
    if (taken.add(m.target)) {
      kept.add(m);
      continue;
    }
    if (m.live) await removeLocalSource(db, m.sourceId, now);
    await _setRoot(db, m.sourceId, null);
  }
  for (final m in kept) {
    if (m.root != m.target) await _setRoot(db, m.sourceId, m.target);
  }
}

Future<void> _setRoot(AppDatabase db, int sourceId, String? root) =>
    db.customUpdate(
      'UPDATE source_mounts SET root = ? WHERE source_id = ?',
      variables: [Variable<String>(root), Variable.withInt(sourceId)],
      updates: {db.sourceMounts},
    );

Future<void> _moveExclusionLabels(AppDatabase db, String documents) async {
  final rows = await db
      .customSelect('SELECT id, display_path FROM excluded_folders')
      .get();
  for (final r in rows) {
    final path = r.read<String>('display_path');
    final moved = _moved(path, documents);
    if (moved == path) continue;
    await db.customUpdate(
      'UPDATE excluded_folders SET display_path = ? WHERE id = ?',
      variables: [
        Variable.withString(moved),
        Variable.withInt(r.read<int>('id')),
      ],
      updates: {db.excludedFolders},
    );
  }
}
