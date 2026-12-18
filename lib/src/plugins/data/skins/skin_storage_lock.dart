import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Cross-process and in-process exclusive lock backed by a lock file under
/// `<data>/skins/`.
///
/// One storage owner isolate per process; the lock serializes processes only.
///
/// Within that owner isolate, an async queue serializes callers on the same
/// canonical lock path so two tasks never open/close the same inode
/// concurrently (which would prematurely release a POSIX `fcntl` lock). Across
/// OS processes, [FileLock.blockingExclusive] blocks concurrent instances.
/// Re-entrant calls within the same async zone pass through without
/// deadlocking; a locked section must not start un-awaited work that calls
/// [withLock].
class SkinStorageLock {
  SkinStorageLock(Directory dataDir, {this.fileName = '.skin-storage.lock'})
    : _dataDir = dataDir,
      root = Directory('${dataDir.path}/skins');

  final Directory _dataDir;
  final Directory root;
  final String fileName;

  File get lockFile => File('${root.path}/$fileName');

  static final _heldZoneKey = Object();
  static final _inProcessTails = <String, Future<void>>{};

  /// Runs [action] while holding the exclusive lock. Refuses if [root] or
  /// [lockFile] is a symbolic link or wrong file type.
  Future<T> withLock<T>(Future<T> Function() action) async {
    final lockKey = p.normalize(lockFile.absolute.path);
    final held = Zone.current[_heldZoneKey] as Set<String>?;
    if (held != null && held.contains(lockKey)) {
      return action();
    }

    final prev = _inProcessTails[lockKey];
    final turn = Completer<void>();
    final nextTail = turn.future;
    _inProcessTails[lockKey] = nextTail;
    if (prev != null) {
      await prev.catchError((Object _) {});
    }

    try {
      _ensureSafeLockParent();
      final lockPath = lockFile.path;
      final lockType = FileSystemEntity.typeSync(lockPath, followLinks: false);
      if (lockType != FileSystemEntityType.notFound &&
          lockType != FileSystemEntityType.file) {
        throw FileSystemException('Lock path is not a regular file', lockPath);
      }
      final raf = await lockFile.open(mode: FileMode.append);
      try {
        await raf.lock(FileLock.blockingExclusive);
        try {
          return await runZoned(
            action,
            zoneValues: {
              _heldZoneKey: {...?held, lockKey},
            },
          );
        } finally {
          await raf.unlock();
        }
      } finally {
        await raf.close();
      }
    } finally {
      if (identical(_inProcessTails[lockKey], nextTail)) {
        _inProcessTails.remove(lockKey);
      }
      turn.complete();
    }
  }

  void _ensureSafeLockParent() {
    final dataType = FileSystemEntity.typeSync(
      _dataDir.path,
      followLinks: false,
    );
    if (dataType == FileSystemEntityType.notFound) {
      _dataDir.createSync(recursive: true);
    } else if (dataType != FileSystemEntityType.directory) {
      throw FileSystemException('Data root is not a directory', _dataDir.path);
    }
    final rootType = FileSystemEntity.typeSync(root.path, followLinks: false);
    if (rootType == FileSystemEntityType.notFound) {
      root.createSync(recursive: false);
    } else if (rootType != FileSystemEntityType.directory) {
      throw FileSystemException('Skins root is not a directory', root.path);
    }
  }
}
