import 'dart:io';

import '../../media/domain/cover_files.dart';

/// The cover files under `<root>/covers/<size>/<2 hex>/`. Links are never
/// followed, and a file not named like a cover is not ours. A failure is
/// reported without its path (paths are personal data).
Future<List<File>> listCoverFiles(Directory root) async {
  Future<bool> isFolder(String path) async =>
      await FileSystemEntity.type(path, followLinks: false) ==
      FileSystemEntityType.directory;
  String nameOf(FileSystemEntity e) =>
      e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);

  final found = <File>[];
  try {
    if (!await isFolder('${root.path}/covers')) return found;
    for (final size in CoverSize.values) {
      final sizeDir = Directory('${root.path}/covers/${size.name}');
      if (!await isFolder(sizeDir.path)) continue;
      await for (final shard in sizeDir.list(followLinks: false)) {
        if (shard is! Directory) continue;
        await for (final file in shard.list(followLinks: false)) {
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

/// Bytes of [files]; one deleted meanwhile counts as nothing.
Future<int> totalFileBytes(Iterable<File> files) async {
  var total = 0;
  for (final file in files) {
    try {
      total += await file.length();
    } on PathNotFoundException {
      // Gone already.
    }
  }
  return total;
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
