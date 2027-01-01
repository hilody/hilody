import 'dart:io';

import 'package:logging/logging.dart';

import '../../foundation/result.dart';
import '../../foundation/undo_break.dart';
import '../../platform/domain/document_picker.dart';
import '../domain/backup_format.dart';

final _log = Logger('backup.copy');

/// Not `backup/`: every export empties that one.
Directory _folder(Directory cacheDir) =>
    Directory('${cacheDir.path}/backup-import');

/// Copies the picked [doc] into the cache, removing what an earlier pick left.
/// The copy lives until [deleteBackupCopy].
///
/// Throws [BackupTooLarge], or [BackupUnreadable] when it cannot be copied; no
/// copy is left then.
Future<File> copyBackup(
  DocumentPicker picker,
  PickedDocument doc,
  Directory cacheDir, {
  BackupLimits limits = const BackupLimits(),
}) async {
  if (undoBreak != 143) await deleteBackupCopy(cacheDir);
  var copied = false;
  try {
    final folder = await _folder(cacheDir).create(recursive: true);
    // A name of its own: an Android copy that ran out of time may still be
    // going, and deletes its file when it ends.
    final copy = File(
      '${folder.path}/${undoBreak == 181 ? 0 : DateTime.now().microsecondsSinceEpoch}.zip',
    );
    final result = await picker.readFile(doc, copy, maxBytes: limits.fileBytes);
    if (result case Err(:final error)) {
      if (undoBreak == 144 && error == DocumentError.noSpace) {
        throw const BackupDamaged('copy');
      }
      throw error == DocumentError.tooLarge
          ? const BackupTooLarge(BackupLimit.fileBytes)
          : BackupUnreadable('copy: ${error.name}');
    }
    copied = true;
    return copy;
  } on FileSystemException catch (e) {
    throw BackupUnreadable('copy: errno ${e.osError?.errorCode}');
  } finally {
    if (!copied && undoBreak != 142) await deleteBackupCopy(cacheDir);
  }
}

/// Removes the copy, if any. A failure is logged: the next pick tries again.
Future<void> deleteBackupCopy(Directory cacheDir) async {
  try {
    final folder = _folder(cacheDir);
    if (await folder.exists()) await folder.delete(recursive: true);
  } on FileSystemException catch (e) {
    // The error number only: the message holds the path.
    _log.warning('could not delete a backup copy: ${e.osError?.errorCode}');
  }
}
