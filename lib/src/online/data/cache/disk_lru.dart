import 'dart:io';
import 'dart:math';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../../media/domain/cover_files.dart';
import 'cover_names.dart';
import 'disk_lru_scan.dart';
import 'lru_index.dart';

export 'disk_lru_scan.dart' show LruEntry, coverTrashPrefix, removeCoverEntity;

final _log = Logger('online.cover');

/// The two files of a stored cover.
class LruHit {
  const LruHit({
    required this.thumbPath,
    required this.fullPath,
    required this.coverKey,
  });

  final String thumbPath;
  final String fullPath;

  /// Content key of the stored image.
  final String coverKey;
}

/// A size-capped folder of cover pairs, `<root>/<group>/<item>.<key>.<size>.jpg`,
/// evicted by last access. It knows nothing about images or plugins.
///
/// Sizes live in memory (the folder is read once, by [scan]); the last access
/// of a file is its modification time, touched on every hit. An item with a
/// hold ([hold]) is never evicted, so the cap may stay exceeded while covers
/// are in use. A group that was purged is dead for the rest of the run: a
/// commit into it fails, so a fetch that finished late leaves nothing behind.
class DiskLru {
  DiskLru({
    required this.root,
    required this.capBytes,
    DateTime Function()? now,
    Random? random,
  }) : _now = now ?? DateTime.now,
       _random = random ?? Random.secure();

  final Directory root;
  final int capBytes;
  final DateTime Function() _now;
  final Random _random;

  final _index = LruIndex();
  Future<void>? _scan;

  /// Bytes of the stored pairs.
  int get totalBytes => _index.totalBytes;

  /// Reads and cleans the folder, once. Every other call waits for it.
  Future<void> scan() => _scan ??= _doScan();

  Future<void> _doScan() async {
    for (final e in await scanCoverRoot(root)) {
      _index.put(e);
    }
  }

  /// Keeps [item] from eviction until the matching [unhold].
  void hold(String item) => _index.hold(item);

  void unhold(String item) => _index.unhold(item);

  bool isHeld(String item) => _index.isHeld(item);

  /// The stored pair of [item] in [group], or null. A hit touches the files.
  Future<LruHit?> lookup(String group, String item) async {
    await scan();
    final entry = _index.entry(group, item);
    if (entry == null || _index.isDead(group)) return null;
    final thumb = _file(group, entry, CoverSize.thumb);
    final full = _file(group, entry, CoverSize.full);
    final ok = await Future.wait([_isPlainFile(thumb), _isPlainFile(full)]);
    if (!ok[0] || !ok[1]) {
      _index.drop(entry);
      await removeCoverEntity(thumb);
      await removeCoverEntity(full);
      return null;
    }
    entry.lastAccess = _now();
    try {
      await full.setLastModified(entry.lastAccess);
    } on FileSystemException {
      // The in-memory order stays right for this run.
    }
    return LruHit(
      thumbPath: thumb.path,
      fullPath: full.path,
      coverKey: entry.coverKey,
    );
  }

  /// A new empty folder for one import under [group], or null for a dead
  /// group. Starts with the temp prefix, so a crash leaves only what the next
  /// scan deletes.
  Future<Directory?> newTempDir(String group) async {
    await scan();
    if (_index.isDead(group)) return null;
    final name =
        '$coverTempPrefix${_random.nextInt(1 << 32).toRadixString(16)}';
    return Directory(p.join(root.path, group, name)).create(recursive: true);
  }

  /// A new empty folder directly under the root, for work that is not a
  /// cover pair (a temporary copy). Starts with the temp prefix, so a crash
  /// leaves only what the next scan deletes, and no group sweep touches it.
  Future<Directory> newRootTempDir() async {
    await scan();
    final name =
        '$coverTempPrefix${_random.nextInt(1 << 32).toRadixString(16)}';
    return Directory(p.join(root.path, name)).create(recursive: true);
  }

  /// Moves the two finished files (the sources, inside the group folder) into
  /// place, `full` first, and indexes them. Null when the group was purged,
  /// even while this ran, or a rename failed: nothing stays behind.
  Future<LruHit?> commit({
    required String group,
    required String item,
    required String coverKey,
    required String thumbSource,
    required String fullSource,
  }) async {
    await scan();
    if (_index.isDead(group)) {
      await _discardDead(group);
      return null;
    }
    final entry = LruEntry(
      group: group,
      item: item,
      coverKey: coverKey,
      bytes: 0,
      lastAccess: _now(),
    );
    final thumb = _file(group, entry, CoverSize.thumb);
    final full = _file(group, entry, CoverSize.full);
    int bytes;
    try {
      await File(fullSource).rename(full.path);
      await File(thumbSource).rename(thumb.path);
      bytes = await thumb.length() + await full.length();
    } on FileSystemException {
      await removeCoverEntity(thumb);
      await removeCoverEntity(full);
      return null;
    }
    // No await from here to the index: a purge cannot slip in between.
    if (_index.isDead(group)) {
      await _discardDead(group);
      return null;
    }
    final old = _index.entry(group, item);
    _index.put(
      LruEntry(
        group: group,
        item: item,
        coverKey: coverKey,
        bytes: bytes,
        lastAccess: entry.lastAccess,
      ),
    );
    if (old != null && old.coverKey != coverKey) await _deleteFiles(old);
    await _evictIfNeeded();
    return LruHit(
      thumbPath: thumb.path,
      fullPath: full.path,
      coverKey: coverKey,
    );
  }

  Future<void> _evictIfNeeded() async {
    for (final e in _index.evict(capBytes)) {
      await _deleteFiles(e);
    }
  }

  /// Removes every cover of [group] and marks it dead. The folder is renamed
  /// first (one atomic step), then deleted.
  Future<void> purgeGroup(String group) async {
    await scan();
    _index.kill(group);
    final dir = Directory(p.join(root.path, group));
    final trash = Directory(
      p.join(
        root.path,
        '$coverTrashPrefix${_random.nextInt(1 << 32).toRadixString(16)}',
      ),
    );
    try {
      await dir.rename(trash.path);
    } on FileSystemException catch (e) {
      if (e is PathNotFoundException) return;
      _log.fine('cover folder rename failed: ${e.osError?.errorCode}');
      await removeCoverEntity(dir);
      return;
    }
    await removeCoverEntity(trash);
  }

  /// Purges every group folder not in [keep]; returns the groups purged.
  Future<List<String>> sweep(Set<String> keep) async {
    await scan();
    final groups = <String>{
      ..._index.groups,
      ...await listCoverGroupFolders(root),
    }..removeAll(keep);
    for (final g in groups) {
      await purgeGroup(g);
    }
    return groups.toList();
  }

  /// A late commit into a purged group may have recreated its folder.
  Future<void> _discardDead(String group) =>
      removeCoverEntity(Directory(p.join(root.path, group)));

  Future<void> _deleteFiles(LruEntry e) async {
    for (final size in CoverSize.values) {
      await removeCoverEntity(_file(e.group, e, size));
    }
  }

  File _file(String group, LruEntry e, CoverSize size) =>
      File(p.join(root.path, group, coverFileName(e.item, e.coverKey, size)));

  static Future<bool> _isPlainFile(File f) async =>
      await FileSystemEntity.type(f.path, followLinks: false) ==
      FileSystemEntityType.file;
}
