import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'schema_guard.dart';

final _log = Logger('database.old_file');

const String _prefix = 'old-';

/// Whether opening the database failed because an older build made the file.
/// Only the text survives the trip from the database isolate.
bool isOldSchemaError(Object error) => '$error'.contains(oldSchemaMessage);

/// Whether opening the database failed because a newer Hilody build made the
/// file (`user_version > schemaVersion`). Never triggers old-schema recovery.
bool isNewerSchemaError(Object error) => '$error'.contains(newerSchemaMessage);

/// Whether opening the database failed because a pre-migration file did not
/// match the supported migration baseline. Never triggers old-schema recovery.
bool isIncompatibleMigrationError(Object error) =>
    '$error'.contains(incompatibleMigrationBaselineMessage);

/// Classification of a database refused by the schema guard or migration
/// preflight.
enum RefusedDatabaseReason { newerVersion, olderOrIncompatible }

/// Returns why opening the database was refused, or null when [error] is some
/// other startup failure.
RefusedDatabaseReason? refusedDatabaseReasonOf(Object error) {
  if (isNewerSchemaError(error)) return RefusedDatabaseReason.newerVersion;
  if (isOldSchemaError(error) || isIncompatibleMigrationError(error)) {
    return RefusedDatabaseReason.olderOrIncompatible;
  }
  return null;
}

const List<String> _refusedDatabaseSuffixes = ['-wal', '-shm', '-journal', ''];

/// Deletes only the refused SQLite database [file] and its journal sidecars
/// (`-wal`, `-shm`, `-journal`) in the same directory. Never follows symlinks
/// and never touches directories or other files.
///
/// Preflights all four entries before deleting anything: if any entry exists
/// with an unexpected filesystem type (such as a symlink or directory), throws
/// [FileSystemException] without following links or deleting any of the four
/// entries.
///
/// Sidecars are deleted before the main database file so an interrupted delete
/// never leaves a stale WAL beside a newly created database.
Future<void> deleteRefusedDatabaseFiles(File file) async {
  final dir = file.parent;
  final name = p.basename(file.path);
  final toDelete = <File>[];
  for (final suffix in _refusedDatabaseSuffixes) {
    final path = p.join(dir.path, '$name$suffix');
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    switch (type) {
      case FileSystemEntityType.notFound:
        continue;
      case FileSystemEntityType.file:
        toDelete.add(File(path));
      case FileSystemEntityType.directory:
      case FileSystemEntityType.link:
      case FileSystemEntityType.pipe:
      case FileSystemEntityType.unixDomainSock:
        throw FileSystemException(
          'Refused to delete unexpected $type at database path',
          path,
        );
    }
  }
  for (final target in toDelete) {
    await target.delete();
  }
  _log.warning('refused database files deleted by user request');
}

/// Moves the database [file] with its `-wal` and `-shm` files, and the folders
/// [companions] next to it, into a new folder `old-<time>`, so the next open
/// makes a new database. Nothing is deleted. The database must be closed.
///
/// [companions] hold files only the database knows about: left in place, the
/// clean-ups would find no row for them in the new database and delete them.
///
/// The database itself moves last, so a folder without it is a move that was
/// cut off; the next call goes on with that folder. Returns the folder.
Future<Directory> setDatabaseAside(
  File file, {
  List<String> companions = const [],
  DateTime? now,
}) async {
  final data = file.parent;
  final name = p.basename(file.path);
  final target = await _targetFolder(data, name, now ?? DateTime.now());
  for (final part in ['$name-wal', '$name-shm', ...companions, name]) {
    final source = p.join(data.path, part);
    final type = FileSystemEntity.typeSync(source, followLinks: false);
    if (type == FileSystemEntityType.notFound) continue;
    final entity = type == FileSystemEntityType.directory
        ? Directory(source)
        : File(source);
    await entity.rename(_free(p.join(target.path, part)));
  }
  _log.warning('the database of an older build was set aside');
  return target;
}

Future<Directory> _targetFolder(
  Directory data,
  String name,
  DateTime now,
) async {
  await for (final entry in data.list(followLinks: false)) {
    if (entry is Directory &&
        p.basename(entry.path).startsWith(_prefix) &&
        !File(p.join(entry.path, name)).existsSync()) {
      return entry;
    }
  }
  final stamp = now.toIso8601String().split('.').first.replaceAll(':', '');
  return Directory(_free(p.join(data.path, '$_prefix$stamp'))).create();
}

/// [path], or the first `path-2`, `path-3`… that does not exist.
String _free(String path) {
  var free = path;
  for (
    var i = 2;
    FileSystemEntity.typeSync(free, followLinks: false) !=
        FileSystemEntityType.notFound;
    i++
  ) {
    free = '$path-$i';
  }
  return free;
}
