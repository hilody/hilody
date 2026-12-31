part of 'stream_store.dart';

/// Keeping the store within its limits, and removing whole sources.
extension StreamStoreUpkeep on StreamStore {
  /// Keeps the song from eviction until the matching [release].
  void hold(StreamKey key) => _slot(key.group, key.item).holds++;

  void release(StreamKey key) {
    final slot = _slot(key.group, key.item);
    if (slot.holds == 0) return;
    if (--slot.holds == 0) _scheduleUpkeep();
  }

  Future<void> setCap(int bytes) {
    _cap = bytes;
    return _upkeep();
  }

  /// Storing is paused: the disk is short of space and dropping songs did not
  /// make up for it.
  bool get outOfSpace => _full;

  /// Whether this system says how much is free, so the reserve can be kept.
  Future<bool> keepsReserve() async {
    await ready;
    await _sweeper.whenIdle();
    return _spaceKnown;
  }

  /// Bytes stored now. Asked of the folder itself when memory cannot know:
  /// another window has it, or a clear left files behind.
  Future<int> measure() async {
    await ready;
    await _own();
    if (!enabled) return _bytesOnDisk();
    if (_full) await _upkeep(askSpace: true);
    return _leftovers ? _bytesOnDisk() : totalBytes;
  }

  Future<int> _bytesOnDisk() async {
    if (!await root.exists()) return 0;
    var bytes = 0;
    for (final dir in await streamGroupFolders(root)) {
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File || !e.path.endsWith('.data')) continue;
        // A data file has holes where nothing was stored: its entry says what
        // is really there.
        final copy = p.withoutExtension(e.path); // <item>.<code>
        final entry = await _entryAt('${p.withoutExtension(copy)}.json');
        if (entry != null && copy.endsWith('.${entry.code}')) {
          bytes += entry.ranges.length;
        } else if (enabled) {
          // Left by a clear. In another window's folder it is not stored yet.
          try {
            bytes += await e.length();
          } on PathNotFoundException {
            // Gone meanwhile.
          }
        }
      }
    }
    return bytes;
  }

  Future<StreamEntryFile?> _entryAt(String path) async {
    try {
      return StreamEntryFile.decode(await File(path).readAsBytes());
    } on FileSystemException {
      return null;
    }
  }

  /// The bytes a limit of [cap] would delete now, in the order they would go.
  Future<int> wouldDrop(int cap) async {
    await ready;
    final total = totalBytes;
    if (total <= cap) return 0;
    var freed = 0;
    for (final held in [false, true]) {
      // A held song goes once released, if the limit is still exceeded then.
      if (held && total - freed <= cap) break;
      for (final copy in await _evictionOrder(held: held)) {
        if (freed >= total - _target(cap)) break;
        freed += copy.ranges.length;
      }
    }
    return freed;
  }

  /// What eviction brings the store down to.
  static int _target(int cap) => cap * 9 ~/ 10;

  void _scheduleUpkeep({bool askSpace = false}) =>
      _home.run(() => unawaited(_upkeep(askSpace: askSpace)));

  /// Drops songs until the store is back under 90 % of its cap and the disk
  /// has its reserve again. Held songs stay, so both may remain exceeded.
  Future<void> _upkeep({bool askSpace = false}) => _sweeper.run(() async {
    if (!enabled) return;
    var short = 0;
    if (askSpace) {
      final free = await _freeSpace(root);
      _spaceKnown = free != null;
      // An unknown answer leaves it to the write failing.
      if (free != null) short = max(0, StreamStore.reservedFreeBytes - free);
    }
    final total = totalBytes;
    final excess = total > _cap ? total - _target(_cap) : 0;
    var freed = 0;
    if (max(short, excess) > 0 && await _own()) {
      for (final copy in await _evictionOrder()) {
        if (freed >= max(short, excess)) break;
        final slot = copy._slot;
        // Both may have changed while an earlier song was being deleted.
        if (slot.holds > 0 || !identical(slot.current, copy)) continue;
        freed += copy.ranges.length;
        await _retire(slot);
      }
    }
    if (askSpace) _full = freed < short;
  });

  /// Songs outside the queue, least recently used first, then the queued ones
  /// in the order [StreamStore.queueOrder] gives them up.
  Future<List<StreamCopy>> _evictionOrder({bool held = false}) async {
    var queue = const <String>[];
    try {
      queue = await queueOrder?.call() ?? queue;
    } on Object catch (e) {
      // The caller may be gone already: its queue then protects nothing.
      _log.warning('stream cache queue unknown: ${e.runtimeType}');
    }
    final rank = {for (var i = 0; i < queue.length; i++) queue[i]: i};
    int of(StreamCopy c) => rank[c.info.trackUid] ?? -1;
    return [
      for (final slot in _slots.values)
        if (slot.current case final copy?
            when (slot.holds > 0) == held &&
                copy._live &&
                copy.ranges.length > 0)
          copy,
    ]..sort((a, b) {
      final byQueue = of(a).compareTo(of(b));
      return byQueue != 0 ? byQueue : a._lastUsed.compareTo(b._lastUsed);
    });
  }

  /// Compares the owner of a source's songs with the one they were stored
  /// for, and deletes them first when it differs. False when the group must
  /// not be used. Only a hash of [owner] reaches the disk.
  Future<bool> claimGroup(StreamRoute route, String uid, String owner) =>
      _groupChain.run(() async {
        await _at('claim');
        if (!enabled || !await _own()) return false;
        final group = _groupName(route, uid);
        final dir = Directory(p.join(root.path, group));
        final mark = File(p.join(dir.path, '.group'));
        final wanted = _hash(owner);
        try {
          final (exists, stored) = await _marks.run(
            () async => (
              await dir.exists(),
              await mark.exists() ? await mark.readAsString() : null,
            ),
          );
          if (stored != wanted) {
            _owners.remove(group);
            if (exists && !await _deleteGroup(group)) return false;
          }
          _owners[group] = wanted;
          await _makeGroup(group);
          return true;
        } on FileSystemException catch (e) {
          _log.warning('stream cache group unusable: ${e.osError?.errorCode}');
          return false;
        }
      });

  /// False when the source's songs may still be there.
  Future<bool> deleteGroup(StreamRoute route, String uid) => _delete(
    () => _groupChain.run(() => _deleteGroup(_groupName(route, uid))),
  );

  /// Deletes the groups of [route] whose source is not in [liveUids]. Call it
  /// only with a list that was really read. False when one may still be there.
  Future<bool> sweepGroups(StreamRoute route, Set<String> liveUids) {
    final live = {for (final uid in liveUids) _groupName(route, uid)};
    return _delete(
      () => _groupChain.run(
        () => _deleteGroups(
          (group) =>
              group.startsWith('${route.name}-') && !live.contains(group),
        ),
      ),
    );
  }

  /// Deletes every stored song; the lock files stay. False when something may
  /// still be there.
  Future<bool> clear() async {
    final done = await _delete(
      () => _groupChain.run(() => _deleteGroups((_) => true)),
    );
    _leftovers = !done;
    return done;
  }

  /// Deletes the groups, on disk or being written, that are [wanted].
  Future<bool> _deleteGroups(bool Function(String group) wanted) async {
    // Also with nothing to delete: a lost folder has to be taken back first.
    if (!await _own()) return false;
    var all = true;
    final known = {
      for (final slot in _slots.values)
        if (slot.current != null) slot.group,
    };
    try {
      for (final dir in await streamGroupFolders(root)) {
        known.add(p.basename(dir.path));
      }
    } on FileSystemException catch (e) {
      _log.warning('stream cache list failed: ${e.osError?.errorCode}');
      all = false;
    }
    for (final group in known) {
      if (wanted(group) && !await _deleteGroup(group)) all = false;
    }
    return all;
  }

  /// Drops each song through its own chain, so queued writes end first, then
  /// removes the folder. False when something stayed.
  Future<bool> _deleteGroup(String group) async {
    final lock = _lock;
    _sealed.add(group);
    try {
      await Future.wait([
        for (final slot in _slots.values.toList())
          if (slot.group == group) _retire(slot),
      ]);
      // Lost meanwhile: the folder may be someone else's now, or was scanned
      // again with songs that were being dropped.
      if (!await _own() || !identical(lock, _lock)) return false;
      await Directory(p.join(root.path, group)).delete(recursive: true);
      return true;
    } on PathNotFoundException {
      return true;
    } on FileSystemException catch (e) {
      _log.warning('stream cache group stays: ${e.osError?.errorCode}');
      return false;
    } finally {
      _sealed.remove(group);
      _changed();
    }
  }
}
