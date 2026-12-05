import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../../media/domain/cover_files.dart';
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

/// Reads the cache folder [root] once and cleans it: links, unknown names,
/// temporary and trash folders and half pairs are deleted, never followed.
/// A missing root is an empty cache. Returns the complete pairs found.
Future<List<LruEntry>> scanCoverRoot(Directory root) async {
  final type = await FileSystemEntity.type(root.path, followLinks: false);
  if (type != FileSystemEntityType.directory) return const [];
  final found = <LruEntry>[];
  List<FileSystemEntity> top;
  try {
    top = await root.list(followLinks: false).toList();
  } on FileSystemException {
    return const [];
  }
  for (final entity in top) {
    final name = p.basename(entity.path);
    if (entity is Directory && isCoverGroupName(name)) {
      found.addAll(await _scanGroup(entity, name));
    } else {
      await removeCoverEntity(entity);
    }
  }
  return found;
}

Future<List<LruEntry>> _scanGroup(Directory dir, String group) async {
  // item -> cover key -> size -> file
  final byItem = <String, Map<String, Map<CoverSize, File>>>{};
  List<FileSystemEntity> children;
  try {
    children = await dir.list(followLinks: false).toList();
  } on FileSystemException {
    return const [];
  }
  for (final entity in children) {
    final parsed = entity is File
        ? parseCoverFileName(p.basename(entity.path))
        : null;
    if (parsed == null) {
      await removeCoverEntity(entity);
      continue;
    }
    ((byItem[parsed.itemKey] ??= {})[parsed.coverKey] ??= {})[parsed.size] =
        entity as File;
  }
  final entries = <LruEntry>[];
  for (final MapEntry(key: item, value: keys) in byItem.entries) {
    LruEntry? best;
    for (final MapEntry(key: coverKey, value: files) in keys.entries) {
      final thumb = files[CoverSize.thumb];
      final full = files[CoverSize.full];
      if (thumb == null || full == null) {
        for (final f in files.values) {
          await removeCoverEntity(f);
        }
        continue;
      }
      try {
        final entry = LruEntry(
          group: group,
          item: item,
          coverKey: coverKey,
          bytes: await thumb.length() + await full.length(),
          lastAccess: await full.lastModified(),
        );
        if (best == null || entry.lastAccess.isAfter(best.lastAccess)) {
          // A newer pair replaces the older one of the same item.
          if (best != null) await _removePair(dir, best);
          best = entry;
        } else {
          await _removePair(dir, entry);
        }
      } on FileSystemException {
        for (final f in files.values) {
          await removeCoverEntity(f);
        }
      }
    }
    if (best != null) entries.add(best);
  }
  return entries;
}

Future<void> _removePair(Directory dir, LruEntry entry) async {
  for (final size in CoverSize.values) {
    await removeCoverEntity(
      File(p.join(dir.path, coverFileName(entry.item, entry.coverKey, size))),
    );
  }
}

/// Names of the group folders directly under [root] (links not followed).
Future<List<String>> listCoverGroupFolders(Directory root) async {
  try {
    return [
      await for (final e in root.list(followLinks: false))
        if (e is Directory && isCoverGroupName(p.basename(e.path)))
          p.basename(e.path),
    ];
  } on FileSystemException {
    return const [];
  }
}
