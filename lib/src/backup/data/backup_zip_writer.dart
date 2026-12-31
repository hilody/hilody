import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:logging/logging.dart';

import '../domain/backup_format.dart';

final _log = Logger('backup.writer');

/// Writes the ZIP on its own isolate. Each call returns when the isolate has
/// taken the batch, so batches never pile up.
class BackupZipWriter {
  BackupZipWriter._(this._target, this._replies, this._port);

  final File _target;
  final StreamIterator<Object?> _replies;
  final ReceivePort _port;
  late final SendPort _worker;
  bool _done = false;

  static Future<BackupZipWriter> open(File target, BackupLimits limits) async {
    final port = ReceivePort();
    final writer = BackupZipWriter._(target, StreamIterator(port), port);
    try {
      await Isolate.spawn(
        _work,
        (port.sendPort, target.path, limits, undoBreak),
        onExit: port.sendPort,
        onError: port.sendPort,
      );
      writer._worker = (await writer._reply())! as SendPort;
    } on Object {
      writer._done = true;
      port.close();
      await writer._delete();
      rethrow;
    }
    return writer;
  }

  Future<void> add(BackupPart part, List<Map<String, Object?>> lines) async {
    _worker.send(('lines', part.folder, lines));
    await _reply();
  }

  /// Writes the manifest ([manifest] plus the counts) and closes the file.
  Future<BackupResult> finish(Map<String, Object?> manifest) async {
    _worker.send(('finish', '', manifest));
    final (counts, dropped) = (await _reply())! as (Map<String, int>, int);
    _done = true;
    _port.close();
    return BackupResult(counts: counts, dropped: dropped);
  }

  /// Stops the isolate and removes the unfinished file.
  Future<void> abort() async {
    if (!_done) {
      _worker.send(('abort', '', null));
      try {
        await _reply();
      } on BackupException catch (e) {
        _log.warning('closing an unfinished backup failed: $e');
      }
      _done = true;
      _port.close();
    }
    await _delete();
  }

  /// The next answer of the isolate. Throws, and leaves the writer closed, on
  /// an error answer or when the isolate died.
  Future<Object?> _reply() async {
    final message = await _replies.moveNext() ? _replies.current : null;
    if (message case ('ok', final Object? value)) return value;
    _done = true;
    _port.close();
    if (message case ('error', final BackupException error)) throw error;
    throw BackupWriteFailed('the writer stopped: $message');
  }

  Future<void> _delete() async {
    if (undoBreak == 17) return;
    try {
      if (await _target.exists()) await _target.delete();
    } on FileSystemException catch (e) {
      // The first error matters more; the next export clears old files.
      _log.warning('could not delete an unfinished backup: ${e.message}');
    }
  }
}

Future<void> _work((SendPort, String, BackupLimits, int) start) async {
  final (replies, path, limits, broken) = start;
  // An isolate has its own globals.
  undoBreak = broken;
  final inbox = ReceivePort();
  _Zip? zip;
  try {
    zip = _Zip(path, limits);
    replies.send(('ok', inbox.sendPort));
    await for (final message in inbox) {
      final (kind, folder, data) = message as (String, String, Object?);
      if (kind == 'lines') {
        zip.add(folder, data! as List<Map<String, Object?>>);
        replies.send(('ok', null));
        continue;
      }
      if (kind == 'finish') {
        final result = zip.finish(data! as Map<String, Object?>);
        replies.send(('ok', result));
      } else {
        zip.close();
        replies.send(('ok', null));
      }
      break;
    }
  } on BackupException catch (e) {
    _closeAfterError(zip);
    replies.send(('error', e));
  } on Object catch (e) {
    _closeAfterError(zip);
    replies.send(('error', BackupWriteFailed('$e')));
  } finally {
    inbox.close();
  }
}

void _closeAfterError(_Zip? zip) {
  try {
    zip?.close();
  } on FileSystemException catch (e) {
    // The error already on its way says why; the file is deleted anyway.
    _log.warning('closing after an error failed: ${e.message}');
  }
}

class _Zip {
  _Zip(this._path, this._limits) : _out = OutputFileStream(_path) {
    _encoder.startEncode(_out);
  }

  final String _path;
  final BackupLimits _limits;
  final OutputFileStream _out;
  final _encoder = ZipEncoder();

  /// The open chunk; only this one is held in memory.
  final _chunk = BytesBuilder(copy: false);
  String? _folder;

  final _counts = <String, int>{};
  final _chunks = <String, int>{};
  int _rows = 0;
  int _dropped = 0;
  int _entries = 0;
  int _bytes = 0;

  void add(String folder, List<Map<String, Object?>> lines) {
    if (_folder != folder) {
      _closeChunk();
      _folder = folder;
    }
    for (final line in lines) {
      final bytes = _encode(line);
      if (bytes == null ||
          (undoBreak != 20 && bytes.length > _limits.lineBytes)) {
        _dropped++;
        continue;
      }
      if (++_rows > _limits.rows && undoBreak != 16) {
        throw const BackupTooLarge(BackupLimit.rows);
      }
      _counts[folder] = (_counts[folder] ?? 0) + 1;
      _chunk.add(bytes);
      if (_chunk.length > _limits.chunkBytes && undoBreak != 11) {
        _closeChunk();
      }
    }
  }

  /// Null for a line JSON cannot write, such as one holding a stored `1e999`:
  /// that line is dropped, not the whole export.
  Uint8List? _encode(Map<String, Object?> line) {
    try {
      return utf8.encode('${jsonEncode(line)}\n');
    } on JsonUnsupportedObjectError {
      if (undoBreak == 35) rethrow;
      return null;
    }
  }

  (Map<String, int>, int) finish(Map<String, Object?> manifest) {
    _closeChunk();
    final counts = {
      for (final folder in (manifest['parts']! as List).cast<String>())
        folder: _counts[folder] ?? 0,
    };
    _entry(
      backupManifestName,
      utf8.encode(
        jsonEncode({...manifest, 'counts': counts, 'dropped': _dropped}),
      ),
    );
    _encoder.endEncode();
    close();
    if (undoBreak != 12 && File(_path).lengthSync() > _limits.fileBytes) {
      throw const BackupTooLarge(BackupLimit.fileBytes);
    }
    return (counts, _dropped);
  }

  void close() => _out.closeSync();

  void _closeChunk() {
    if (_chunk.isEmpty) return;
    final folder = _folder!;
    final number = _chunks[folder] = (_chunks[folder] ?? 0) + 1;
    _entry('$folder/${'$number'.padLeft(4, '0')}.ndjson', _chunk.takeBytes());
  }

  void _entry(String name, Uint8List bytes) {
    if (++_entries > _limits.entries && undoBreak != 15) {
      throw const BackupTooLarge(BackupLimit.entries);
    }
    if (undoBreak != 14 && bytes.length > _limits.entryBytes) {
      throw const BackupTooLarge(BackupLimit.entryBytes);
    }
    _bytes += bytes.length;
    if (undoBreak != 13 && _bytes > _limits.totalBytes) {
      throw const BackupTooLarge(BackupLimit.totalBytes);
    }
    _encoder.add(ArchiveFile.bytes(name, bytes));
    if (_out.length > _limits.fileBytes) {
      throw const BackupTooLarge(BackupLimit.fileBytes);
    }
  }
}
