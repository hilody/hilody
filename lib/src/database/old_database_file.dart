import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'schema_guard.dart';

final _log = Logger('database.old_file');

/// Whether opening the database failed because an older build made the file.
/// Only the text survives the trip from the database isolate.
bool isOldSchemaError(Object error) => '$error'.contains(oldSchemaMessage);

/// Renames the database [file] and its `-wal` and `-shm` files, so the next
/// open makes a new one. Nothing is deleted. The database must be closed.
/// Returns the new file.
Future<File> setDatabaseAside(File file, {DateTime? now}) async {
  final stamp = (now ?? DateTime.now())
      .toIso8601String()
      .split('.')
      .first
      .replaceAll(':', '');
  final base = p.join(
    file.parent.path,
    '${p.basenameWithoutExtension(file.path)}-old-$stamp',
  );
  var target = '$base.db';
  for (var i = 2; File(target).existsSync(); i++) {
    target = '$base-$i.db';
  }
  // The log files first: a new database must never find those of the old one.
  for (final suffix in const ['-wal', '-shm', '']) {
    final part = File('${file.path}$suffix');
    if (part.existsSync()) await part.rename('$target$suffix');
  }
  _log.warning('the database of an older build was set aside');
  return File(target);
}
