import 'dart:io';
import 'dart:math';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../../media/domain/cover_files.dart';
import 'cover_file_ops.dart';
import 'cover_names.dart';
import 'disk_lru_scan.dart';
import 'lru_index.dart';

export 'disk_lru_scan.dart' show LruEntry, coverTrashPrefix, removeCoverEntity;

final _log = Logger('online.cover');

enum _FileState { ok, broken, unknown }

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

/// A size-capped folder of cover pairs,
/// `<root>/<group>/<item>.<key>.<size>.jpg`, evicted by last access. It knows nothing about images or plugins.
///
/// Sizes live in memory (the folder is read once, by [scan]); the last access
/// of a file is its modification time, touched on every hit. An item with a
/// hold ([hold]) is never evicted, so the cap may stay exceeded while covers
/// are in use. A folder is open, sealed (reads only: its install left, the
/// covers the library needs stay) or dead (purged). A commit into a sealed or
/// dead folder fails and removes only the files it moved itself, so a fetch
/// that finished late leaves nothing behind and takes nothing else with it.
/// Live folders share [capBytes]; trimmed sealed folders share
/// [sealedCapBytes].
class DiskLru {
  DiskLru({
    required this.root,
    required this.capBytes,
    int? sealedCapBytes,
    this._files = const CoverFileOps(),
    DateTime Function()? now,
    Random? random,
  }) : sealedCapBytes = sealedCapBytes ?? capBytes,
       _now = now ?? DateTime.now,
       _random = random ?? Random.secure();

  final Directory root;
  final int capBytes;
  final int sealedCapBytes;
  final CoverFileOps _files;
  final DateTime Function() _now;
  final Random _random;

  final _index = LruIndex();
  Future<void>? _scan;

  /// Bytes of the stored pairs.
  int get totalBytes => _index.totalBytes;

  /// Reads and cleans the folder, once. Every other call waits for it.
  Future<void> scan() => _scan ??= _doScan();

  Future<void> _doScan() async {
    final found = await scanCoverRoot(root, _files);
    for (final e in found.entries) {
      _index.put(e);
    }
    _unreadable = found.unreadable;
    _rootUnreadable = found.rootUnreadable;
  }

  var _unreadable = const <String>{};
  var _rootUnreadable = false;

  /// Whether the folder of [group] could not be read in full by the scan: it
  /// is neither trimmed, swept nor purged in this run.
  bool isUnreadable(String group) =>
      _rootUnreadable || _unreadable.contains(group);

  /// A live row of a cover plugin owns [group]: its pairs count against the
  /// live cap.
  void markOwned(String group) => _index.markOwned(group);

  /// Keeps [item] from eviction until the matching [unhold].
  void hold(String item) => _index.hold(item);

  /// The last hold of an item may free what an eviction had to leave: one
  /// pass then runs for all the releases of this turn.
  void unhold(String item) {
    _index.unhold(item);
    if (!_index.overCap || _index.isHeld(item)) return;
    _evictionDue ??= Future.microtask(() {
      _evictionDue = null;
      return _evictIfNeeded();
    });
  }

  Future<void>? _evictionDue;

  bool isHeld(String item) => _index.isHeld(item);

  /// The stored pair of [item] in [group], or null. A hit touches the files.
  Future<LruHit?> lookup(String group, String item) async {
    await scan();
    final entry = _index.entry(group, item);
    if (entry == null || _index.isDead(group)) return null;
    final thumb = _file(group, entry, CoverSize.thumb);
    final full = _file(group, entry, CoverSize.full);
    final state = await Future.wait([_state(thumb), _state(full)]);
    if (state.contains(_FileState.unknown)) return null;
    if (state.contains(_FileState.broken)) {
      // Proven: the folder is there and a file is missing or no plain file.
      _index.drop(entry);
      await _files.delete(thumb);
      await _files.delete(full);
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

  /// A new empty folder for one import under [group], or null for a sealed
  /// or dead group. Starts with the temp prefix, so a crash leaves only what
  /// the next scan deletes.
  Future<Directory?> newTempDir(String group) async {
    await scan();
    if (!_index.isOpen(group)) return null;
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
  /// place, `full` first, and indexes them. Null when the group is sealed or
  /// dead, even if that happened while this ran, or a rename failed: the files
  /// this call moved are removed, unless they are the pair already indexed
  /// for the item.
  Future<LruHit?> commit({
    required String group,
    required String item,
    required String coverKey,
    required String thumbSource,
    required String fullSource,
  }) async {
    await scan();
    if (!_index.isOpen(group)) return null;
    // Only a live install's job commits into an open folder.
    _index.markOwned(group);
    final entry = LruEntry(
      group: group,
      item: item,
      coverKey: coverKey,
      bytes: 0,
      lastAccess: _now(),
    );
    final thumb = _file(group, entry, CoverSize.thumb);
    final full = _file(group, entry, CoverSize.full);
    final moved = <File>[];
    int bytes;
    try {
      await _files.rename(fullSource, full.path);
      moved.add(full);
      await _files.rename(thumbSource, thumb.path);
      moved.add(thumb);
      bytes = await thumb.length() + await full.length();
    } on FileSystemException {
      await _discardMoved(group, item, coverKey, moved);
      return null;
    }
    // No await from here to the index: a seal or purge cannot slip in between.
    if (!_index.isOpen(group)) {
      await _discardMoved(group, item, coverKey, moved);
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

  /// Removes the files a refused commit moved, except when they are the pair
  /// indexed for the item (same item and cover key = same file names).
  Future<void> _discardMoved(
    String group,
    String item,
    String coverKey,
    List<File> moved,
  ) async {
    if (_index.entry(group, item)?.coverKey == coverKey) return;
    for (final f in moved) {
      await _files.delete(f);
    }
  }

  Future<void> _evictIfNeeded() async {
    for (final e in _index.evict(capBytes, sealedCap: sealedCapBytes)) {
      await _deleteFiles(e);
    }
  }

  /// Deletes every stored pair no [hold] keeps, in every group. The temporary
  /// folders of running imports stay. Throws, after trying them all, when a
  /// file could not be removed; its pair stays indexed.
  Future<void> clearUnheld() async {
    await scan();
    var stayed = 0;
    for (final e in _index.entries) {
      // A hold or a newer commit may have arrived during the deletions.
      if (_index.isHeld(e.item) ||
          !identical(_index.entry(e.group, e.item), e)) {
        continue;
      }
      _index.drop(e);
      await _deleteFiles(e);
      final left = await Future.wait([
        for (final size in CoverSize.values)
          _files.type(_file(e.group, e, size).path),
      ]);
      if (left.any((t) => t != FileSystemEntityType.notFound)) {
        stayed++;
        if (_index.entry(e.group, e.item) == null) _index.put(e);
      }
    }
    if (stayed > 0) {
      throw FileSystemException('$stayed cached covers not deleted');
    }
  }

  /// Seals [group] at once: reads stay allowed, nothing new goes in.
  void seal(String group) => _index.seal(group);

  /// Clears sealed and dead: the group's source is live again.
  void reopen(String group) => _index.reopen(group);

  /// Whether [group] must be reopened before its live install uses it.
  bool needsReopen(String group) => !_index.isOpen(group);

  /// Deletes the stored pairs of the sealed [group] whose item is not in
  /// [keep], then purges the folder when no pair is left. [stop] is asked
  /// before every deletion; true ends the trim there and returns false.
  Future<bool> trim(
    String group,
    Set<String> keep,
    Future<bool> Function() stop,
  ) async {
    await scan();
    if (isUnreadable(group)) return false;
    for (final e in _index.entriesOf(group)) {
      if (keep.contains(e.item)) continue;
      if (await stop()) return false;
      _index.drop(e);
      await _deleteFiles(e);
    }
    if (_index.entriesOf(group).isEmpty) {
      if (keep.isEmpty || await _hasNoCoverFile(group)) {
        if (await stop()) return false;
        await purgeGroup(group);
      }
    } else {
      _index.markTrimmed(group);
      await _evictIfNeeded();
    }
    return true;
  }

  /// A fresh, successful listing of the folder shows no cover file (a
  /// missing folder counts). A failed listing proves nothing.
  Future<bool> _hasNoCoverFile(String group) async {
    final dir = Directory(p.join(root.path, group));
    // A missing folder needs no purge, and `notFound` may be a stat error.
    try {
      return !(await _files.list(dir))
          .any((e) => parseCoverFileName(p.basename(e.path)) != null);
    } on FileSystemException {
      return false;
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

  /// Every group folder on disk or in the index.
  Future<Set<String>> knownGroups() async {
    await scan();
    return {
      ..._index.groups,
      ...await listCoverGroupFolders(root, _files) ?? const <String>[],
    };
  }

  Future<void> _deleteFiles(LruEntry e) async {
    for (final size in CoverSize.values) {
      await _files.delete(_file(e.group, e, size));
    }
  }

  File _file(String group, LruEntry e, CoverSize size) =>
      File(p.join(root.path, group, coverFileName(e.item, e.coverKey, size)));

  /// A plain file is `ok`; a link, folder or other entry is `broken`; a
  /// missing file is `broken` only when the size read says "not found", any
  /// other answer is `unknown` and the entry stays.
  Future<_FileState> _state(File f) async {
    final type = await _files.type(f.path);
    if (type == FileSystemEntityType.file) return _FileState.ok;
    if (type != FileSystemEntityType.notFound) return _FileState.broken;
    // `notFound` is also what a stat error says: only a size read that
    // fails with "not found" proves the file is gone.
    try {
      await _files.length(f);
      return _FileState.unknown;
    } on PathNotFoundException {
      return _FileState.broken;
    } on FileSystemException {
      return _FileState.unknown;
    }
  }
}
