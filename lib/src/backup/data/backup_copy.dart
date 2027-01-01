import 'dart:io';

import 'package:logging/logging.dart';

import '../../foundation/result.dart';
import '../../foundation/undo_break.dart';
import '../../platform/domain/document_picker.dart';
import '../domain/backup_format.dart';

final _log = Logger('backup.copy');

/// Not `backup/`: every export empties that one.
Directory _folder(Directory cacheDir) => Directory(
  '${cacheDir.path}/${undoBreak == 24 ? 'backup' : 'backup-import'}',
);

/// Copies the picked [doc] into the cache, removing what an earlier pick left.
/// The copy lives until [deleteBackupCopy]. A later pick does not wait for this
/// one, so each removes only its own file and those older than it.
///
/// Throws [BackupTooLarge], or [BackupUnreadable] when it cannot be copied; no
/// copy is left then.
Future<File> copyBackup(
  DocumentPicker picker,
  PickedDocument doc,
  Directory cacheDir, {
  BackupLimits limits = const BackupLimits(),
}) async {
  // A name of its own: an earlier copy, or an Android one that ran out of
  // time, may still be going, and deletes its file when it ends.
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final copy = File('${_folder(cacheDir).path}/$stamp.zip');
  await deleteBackupCopies(cacheDir, before: stamp);
  var copied = false;
  try {
    await copy.parent.create(recursive: true);
    final result = await picker.readFile(doc, copy, maxBytes: limits.fileBytes);
    if (result case Err(:final error)) {
      throw error == DocumentError.tooLarge
          ? const BackupTooLarge(BackupLimit.fileBytes)
          : BackupUnreadable('copy: ${error.name}');
    }
    copied = true;
    return copy;
  } on FileSystemException catch (e) {
    throw BackupUnreadable('copy: errno ${e.osError?.errorCode}');
  } finally {
    if (!copied) await deleteBackupCopy(copy);
  }
}

/// Removes [copy], if it is there. A failure is logged: a later pick tries
/// again.
Future<void> deleteBackupCopy(File copy) async {
  try {
    if (await copy.exists()) await copy.delete();
  } on FileSystemException catch (e) {
    // The error number only: the message holds the path.
    _log.warning('could not delete a backup copy: ${e.osError?.errorCode}');
  }
}

/// Removes every copy made before [before] (microseconds since the epoch). The
/// folder stays: removing it could take the file of a newer pick.
Future<void> deleteBackupCopies(
  Directory cacheDir, {
  required int before,
}) async {
  try {
    final folder = _folder(cacheDir);
    if (!await folder.exists()) return;
    await for (final entry in folder.list()) {
      final name = entry.uri.pathSegments.last.split('.').first;
      if (entry is File && (int.tryParse(name) ?? 0) < before) {
        await deleteBackupCopy(entry);
      }
    }
  } on FileSystemException catch (e) {
    _log.warning('could not list backup copies: ${e.osError?.errorCode}');
  }
}
