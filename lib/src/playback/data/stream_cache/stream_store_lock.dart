import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'stream_store_scan.dart';

final _log = Logger('playback.stream_cache');

/// Ownership of the store folder: an exclusive lock on `.lock`, plus a random
/// code in `.owner` that tells whether the folder is still the one that was
/// locked.
///
/// The OS lock belongs to the process, and closing any handle of `.lock` drops
/// it, so nothing else may ever open that file.
class StreamStoreLock {
  StreamStoreLock._(this._path, this._file, this._code);

  /// Folders this process holds: a second lock call would succeed, and closing
  /// its handle would release the first one. It is per isolate, so only the main
  /// isolate may open a store.
  static final _held = <String>{};

  final String _path;
  final RandomAccessFile _file;
  final String _code;

  /// Null when another store, here or in another process, has the folder, or
  /// it cannot be written.
  static Future<StreamStoreLock?> acquire(Directory dir, String code) async {
    final String path;
    try {
      await dir.create(recursive: true);
      path = await dir.resolveSymbolicLinks();
    } on FileSystemException catch (e) {
      _log.warning('stream cache folder unusable: ${e.osError?.errorCode}');
      return null;
    }
    if (!_held.add(path)) return null;
    RandomAccessFile? file;
    try {
      await removeLink(p.join(path, '.lock'));
      await removeLink(p.join(path, '.owner'));
      // Append: never truncates, and an exclusive lock needs write access.
      file = await File(p.join(path, '.lock')).open(mode: FileMode.append);
      await file.lock(FileLock.exclusive);
      await File(p.join(path, '.owner')).writeAsString(code, flush: true);
      return StreamStoreLock._(path, file, code);
    } on FileSystemException catch (e) {
      _log.info('stream cache not locked: ${e.osError?.errorCode}');
      await file?.close();
      _held.remove(path);
      return null;
    }
  }

  /// False once the folder was deleted, recreated or taken over.
  Future<bool> stillMine() async {
    try {
      return await File(p.join(_path, '.owner')).readAsString() == _code;
    } on FileSystemException {
      // Gone or unreadable: either way it is no proof of ownership.
      return false;
    }
  }

  Future<void> release() async {
    try {
      await _file.close();
    } on FileSystemException catch (e) {
      _log.warning('stream cache unlock failed: ${e.osError?.errorCode}');
    }
    _held.remove(_path);
  }
}
