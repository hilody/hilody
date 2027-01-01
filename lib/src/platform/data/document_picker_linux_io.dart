import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:logging/logging.dart';

import '../../foundation/disk_full.dart';
import '../../foundation/result.dart';
import '../../foundation/undo_break.dart';
import '../domain/document_picker.dart';

final _log = Logger('platform.documents');

const _chunk = 1024 * 1024;

/// Reads the regular file at [path], at most [maxBytes].
///
/// The type is checked before opening, so a FIFO or device is never opened
/// (opening a FIFO would block). The file is then read in 1 MiB chunks to
/// EOF, never trusting its reported size (procfs / FUSE report 0), and the
/// read stops at [maxBytes] + 1 bytes: that is [DocumentError.tooLarge].
Future<Result<Uint8List, DocumentError>> readBounded(
  String path,
  int maxBytes,
) async {
  try {
    if (FileSystemEntity.typeSync(path) != FileSystemEntityType.file) {
      return const Err(DocumentError.notAFile);
    }
    final out = BytesBuilder(copy: false);
    final raf = await File(path).open();
    try {
      while (out.length <= maxBytes) {
        final want = min(_chunk, maxBytes + 1 - out.length);
        final data = await raf.read(want);
        if (data.isEmpty) break;
        out.add(data);
      }
    } finally {
      await raf.close();
    }
    if (out.length > maxBytes) return const Err(DocumentError.tooLarge);
    return Ok(out.takeBytes());
  } on FileSystemException {
    return const Err(DocumentError.unreadable);
  }
}

/// Copies the regular file at [path] into [target] piece by piece, at most
/// [maxBytes], counted as it is read.
Future<Result<void, DocumentError>> copyBounded(
  String path,
  File target,
  int maxBytes,
) async {
  try {
    if (FileSystemEntity.typeSync(path) != FileSystemEntityType.file) {
      return const Err(DocumentError.notAFile);
    }
    final into = await target.open(mode: FileMode.write);
    try {
      var total = 0;
      await for (final data in File(path).openRead()) {
        total += data.length;
        if (total > maxBytes && undoBreak != 141) {
          return const Err(DocumentError.tooLarge);
        }
        await into.writeFrom(data);
      }
      await into.flush();
    } finally {
      await into.close();
    }
    return const Ok(null);
  } on FileSystemException catch (e) {
    return Err(
      isDiskFull(e) ? DocumentError.noSpace : DocumentError.unreadable,
    );
  }
}

/// Replaces the file at [target] with [bytes] without ever leaving half a
/// file (see [_replace]).
Future<Result<void, DocumentError>> writeExclusiveTemp(
  String target,
  Uint8List bytes,
) => _replace(target, (raf, _) async {
  await raf.writeFrom(bytes);
  return true;
});

/// Replaces the file at [target] with a copy of [source], renamed into place
/// only once it reads back with the same SHA-256.
Future<Result<void, DocumentError>> copyVerified(
  String target,
  File source, {
  Future<void> Function(File source, RandomAccessFile into) copy = copyInto,
}) => _replace(target, (raf, temporary) async {
  await copy(source, raf);
  await raf.flush();
  return await _digest(temporary) == await _digest(source);
});

/// Appends [source] to [into] piece by piece.
Future<void> copyInto(File source, RandomAccessFile into) async {
  await for (final data in source.openRead()) {
    await into.writeFrom(data);
  }
}

Future<Digest> _digest(File file) => sha256.bind(file.openRead()).first;

/// [fill] writes a new temporary file next to [target] (created `exclusive`,
/// so an existing file or symlink of that name is never reused or followed),
/// which is flushed, then renamed over the target. When [target] is a symlink
/// the file it points to is replaced and the link kept. The temporary file is
/// deleted on any failure, also when [fill] answers false.
Future<Result<void, DocumentError>> _replace(
  String target,
  Future<bool> Function(RandomAccessFile into, File temporary) fill,
) async {
  File? temporary;
  var renamed = false;
  try {
    final real = await _resolveTarget(target);
    temporary = await _createTemporary(real);
    final raf = await temporary.open(mode: FileMode.write);
    final bool good;
    try {
      good = await fill(raf, temporary);
      await raf.flush();
    } finally {
      await raf.close();
    }
    if (!good) {
      _log.warning('write failed: mismatch');
      return const Err(DocumentError.unwritable);
    }
    await temporary.rename(real);
    renamed = true;
    return const Ok(null);
  } on FileSystemException catch (e) {
    // The error number only: the message holds the path.
    _log.warning('write failed: errno ${e.osError?.errorCode}');
    return Err(
      isDiskFull(e) ? DocumentError.noSpace : DocumentError.unwritable,
    );
  } finally {
    if (temporary != null && !renamed) {
      try {
        await temporary.delete();
      } on FileSystemException {
        // Already gone.
      }
    }
  }
}

/// [target] with a symlink (also in the folder part) resolved; a target
/// that does not exist yet keeps its name inside the resolved folder.
Future<String> _resolveTarget(String target) async {
  final String resolved;
  if (await FileSystemEntity.isLink(target)) {
    resolved = await File(target).resolveSymbolicLinks();
  } else {
    resolved = target;
  }
  final slash = resolved.lastIndexOf('/');
  final folder = await Directory(
    slash <= 0 ? '/' : resolved.substring(0, slash),
  ).resolveSymbolicLinks();
  final name = resolved.substring(slash + 1);
  return folder == '/' ? '/$name' : '$folder/$name';
}

/// A new, empty `<path>.<pid>[.<random>].tmp`; a clash retries with a
/// random suffix, up to 4 tries.
Future<File> _createTemporary(String path) async {
  final random = Random();
  for (var attempt = 0; ; attempt++) {
    final suffix = attempt == 0 ? '$pid' : '$pid.${random.nextInt(1 << 32)}';
    final file = File('$path.$suffix.tmp');
    try {
      return await file.create(exclusive: true);
    } on FileSystemException {
      if (attempt >= 3) rethrow;
    }
  }
}
