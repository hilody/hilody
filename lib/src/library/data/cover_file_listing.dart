import 'dart:io';
import 'dart:isolate';

import '../../media/domain/cover_files.dart';

/// The cover files under `<root>/covers/<size>/<2 hex>/`. Links are never
/// followed, and a file not named like a cover is not ours. A failure is
/// reported without its path (paths are personal data).
Future<List<File>> listCoverFiles(Directory root) =>
    Isolate.run(() => _walk(root));

/// Bytes of those files; one deleted meanwhile counts as nothing. Listed and
/// measured in one isolate: ten thousand covers are twenty thousand calls.
Future<int> coverFilesBytes(Directory root) => Isolate.run(() {
  var total = 0;
  for (final file in _walk(root)) {
    try {
      total += file.lengthSync();
    } on PathNotFoundException {
      // Gone already.
    }
  }
  return total;
});

List<File> _walk(Directory root) {
  bool isFolder(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) ==
      FileSystemEntityType.directory;
  String nameOf(FileSystemEntity e) =>
      e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);

  final found = <File>[];
  try {
    if (!isFolder('${root.path}/covers')) return found;
    for (final size in CoverSize.values) {
      final sizeDir = Directory('${root.path}/covers/${size.name}');
      if (!isFolder(sizeDir.path)) continue;
      for (final shard in sizeDir.listSync(followLinks: false)) {
        if (shard is! Directory) continue;
        for (final file in shard.listSync(followLinks: false)) {
          final name = nameOf(file);
          if (file is File &&
              name.endsWith('.jpg') &&
              isCoverKey(
                '${nameOf(shard)}/${name.substring(0, name.length - 4)}',
              )) {
            found.add(file);
          }
        }
      }
    }
  } on FileSystemException catch (e) {
    throw FileSystemException('covers not listed', null, e.osError);
  }
  return found;
}

/// Deletes every one of [files] with [delete], then throws when some stayed.
Future<void> deleteAllFiles(
  Iterable<File> files, [
  Future<void> Function(File)? delete,
]) async {
  var stayed = 0;
  for (final file in files) {
    try {
      await (delete == null ? file.delete() : delete(file));
    } on PathNotFoundException {
      // Gone already.
    } on FileSystemException {
      stayed++;
    }
  }
  if (stayed > 0) throw FileSystemException('$stayed cover files not deleted');
}
