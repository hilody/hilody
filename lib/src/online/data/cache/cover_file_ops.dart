import 'dart:io';

import 'disk_lru_scan.dart';

/// The file operations the cache does. A seam: a test holds one of them to
/// put a seal or a reinstall between two steps, or makes one fail to prove
/// that an I/O error never counts as "nothing there".
class CoverFileOps {
  const CoverFileOps();

  /// Moves the file [from] to [to] (an existing [to] is replaced).
  Future<void> rename(String from, String to) async {
    await File(from).rename(to);
  }

  /// The type of [path], links not followed. `notFound` is also what a stat
  /// error gives: it proves nothing about a file unless its folder is a
  /// directory.
  Future<FileSystemEntityType> type(String path) =>
      FileSystemEntity.type(path, followLinks: false);

  /// The entries of [dir]; throws [FileSystemException] when it cannot be
  /// read.
  Future<List<FileSystemEntity>> list(Directory dir) =>
      dir.list(followLinks: false).toList();

  Future<int> length(File file) => file.length();

  Future<DateTime> modified(File file) => file.lastModified();

  /// Deletes [entity] without following links; failures are logged.
  Future<void> delete(FileSystemEntity entity) => removeCoverEntity(entity);
}
