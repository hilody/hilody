import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../../media/domain/cover_files.dart';
import 'cover_file_ops.dart';
import 'cover_names.dart';

final _log = Logger('online.cover');

/// Prefix of a folder that is being deleted after a purge.
const String coverTrashPrefix = '.kanaru-trash-';

/// One stored cover: a complete `thumb` + `full` pair.
class LruEntry {
  LruEntry({
    required this.group,
    required this.item,
    required this.coverKey,
    required this.bytes,
    required this.lastAccess,
  });

  final String group;
  final String item;
  final String coverKey;
  final int bytes;
  DateTime lastAccess;
}

/// Deletes [entity] without following it: a link is unlinked, a folder is
/// emptied, never the target. Failures are logged by error code only (paths
/// are personal data).
Future<void> removeCoverEntity(FileSystemEntity entity) async {
  try {
    if (entity is Directory) {
      await entity.delete(recursive: true);
    } else {
      await entity.delete();
    }
  } on FileSystemException catch (e) {
    if (e is PathNotFoundException) return;
    _log.fine('cover cache cleanup failed: ${e.osError?.errorCode}');
  }
}

/// What one read of the cache folder found.
class CoverScan {
  /// The complete pairs found.
  final entries = <LruEntry>[];

  /// Group folders that could not be read in full (a failed listing, a
  /// failed size or time of a pair). They are left alone: not trimmed, not
  /// swept, not purged in this run.
  final unreadable = <String>{};

  /// The root itself could not be listed: no folder is known to be empty.
  var rootUnreadable = false;
}

/// Reads the cache folder [root] once and cleans it: links, unknown names,
/// temporary and trash folders and half pairs are deleted, never followed.
/// A missing root is an empty cache. A listing or a size that fails is never
/// read as "empty": the folder is reported in [CoverScan.unreadable] and its
/// files stay.
Future<CoverScan> scanCoverRoot(Directory root, CoverFileOps files) async {
  final result = CoverScan();
  final type = await files.type(root.path);
  if (type != FileSystemEntityType.directory) return result;
  List<FileSystemEntity> top;
  try {
    top = await files.list(root);
  } on FileSystemException {
    result.rootUnreadable = true;
    return result;
  }
  for (final entity in top) {
    final name = p.basename(entity.path);
    if (entity is Directory && isCoverGroupName(name)) {
      await _scanGroup(entity, name, files, result);
    } else {
      await files.delete(entity);
    }
  }
  return result;
}

Future<void> _scanGroup(
  Directory dir,
  String group,
  CoverFileOps files,
  CoverScan result,
) async {
  // item -> cover key -> size -> file
  final byItem = <String, Map<String, Map<CoverSize, File>>>{};
  List<FileSystemEntity> children;
  try {
    children = await files.list(dir);
  } on FileSystemException {
    result.unreadable.add(group);
    return;
  }
  for (final entity in children) {
    final parsed = entity is File
        ? parseCoverFileName(p.basename(entity.path))
        : null;
    if (parsed == null) {
      await files.delete(entity);
      continue;
    }
    ((byItem[parsed.itemKey] ??= {})[parsed.coverKey] ??= {})[parsed.size] =
        entity as File;
  }
  for (final MapEntry(key: item, value: keys) in byItem.entries) {
    LruEntry? best;
    for (final MapEntry(key: coverKey, value: pair) in keys.entries) {
      final thumb = pair[CoverSize.thumb];
      final full = pair[CoverSize.full];
      if (thumb == null || full == null) {
        for (final f in pair.values) {
          await files.delete(f);
        }
        continue;
      }
      try {
        final entry = LruEntry(
          group: group,
          item: item,
          coverKey: coverKey,
          bytes: await files.length(thumb) + await files.length(full),
          lastAccess: await files.modified(full),
        );
        if (best == null || entry.lastAccess.isAfter(best.lastAccess)) {
          // A newer pair replaces the older one of the same item.
          if (best != null) await _removePair(dir, best, files);
          best = entry;
        } else {
          await _removePair(dir, entry, files);
        }
      } on FileSystemException {
        // Unknown size: the pair may be a kept cover. Leave it.
        result.unreadable.add(group);
      }
    }
    if (best != null) result.entries.add(best);
  }
}

Future<void> _removePair(
  Directory dir,
  LruEntry entry,
  CoverFileOps files,
) async {
  for (final size in CoverSize.values) {
    await files.delete(
      File(p.join(dir.path, coverFileName(entry.item, entry.coverKey, size))),
    );
  }
}

/// Names of the group folders directly under [root] (links not followed);
/// null when the root cannot be listed.
Future<List<String>?> listCoverGroupFolders(
  Directory root,
  CoverFileOps files,
) async {
  try {
    return [
      for (final e in await files.list(root))
        if (e is Directory && isCoverGroupName(p.basename(e.path)))
          p.basename(e.path),
    ];
  } on FileSystemException {
    return null;
  }
}
