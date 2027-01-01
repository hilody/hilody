import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../../foundation/async/serial_chain.dart';
import '../../../platform/data/free_space.dart';
import 'byte_ranges.dart';
import 'stream_entry_file.dart';
import 'stream_store_lock.dart';
import 'stream_store_scan.dart';

part 'stream_copy.dart';
part 'stream_store_upkeep.dart';

final _log = Logger('playback.stream_cache');

/// The on-disk cache of remote audio,
/// `<root>/<group>/<item>.<code>.data` plus `<item>.json`.
///
/// It never throws for a disk problem: a song it cannot store is simply not
/// cached. Nothing is read or written until [ready] completed, and never when
/// another process owns the folder.
class StreamStore {
  StreamStore(
    this.root, {
    int capBytes = 1 << 30,
    this.queueOrder,
    this._freeSpace = freeSpaceBytes,
    Random? random,
    @visibleForTesting this._pause,
  }) : _cap = capBytes,
       _random = random ?? Random.secure() {
    ready = _open();
  }

  final Directory root;
  final Random _random;
  final Future<int?> Function(Directory dir) _freeSpace;

  /// `tracks.uid` of the play queue, the first to give up first. Asked only
  /// when something has to go.
  final FutureOr<List<String>> Function()? queueOrder;

  /// Lets a test stop the disk work at a named step.
  final Future<void> Function(String step)? _pause;

  /// Queued bytes waiting for the disk; past this a chunk is not stored.
  static const maxPendingBytes = 4 << 20;

  /// The most a once-per-copy head may hold.
  static const maxHeadBytes = 16 << 20;

  /// The entry file is rewritten after this many new bytes.
  static const commitEveryBytes = 8 << 20;

  /// Free space left to the rest of the device.
  static const reservedFreeBytes = 500 << 20;

  /// Free space is asked again after this many written bytes.
  static const spaceCheckEveryBytes = 64 << 20;

  /// Completes when the folder was locked and scanned, or given up on.
  late final Future<void> ready;

  /// Scheduled work starts here, outside the zone of any song's chain.
  final Zone _home = Zone.current;

  final _slots = <String, _Slot>{};
  final _changes = StreamController<void>.broadcast();
  StreamStoreLock? _lock;
  Future<void>? _recovering;
  var _scanned = false;
  var _closed = false;

  /// The last clear left files that memory no longer knows.
  var _leftovers = false;

  /// The last question about free space got an answer.
  var _spaceKnown = false;
  var _pending = 0;

  /// The queue overflowed and has not drained to half yet.
  var _backlogged = false;
  int _cap;
  var _sinceSpaceCheck = 0;

  /// The disk is short of space and dropping songs did not make up for it.
  var _full = false;

  /// Runs eviction passes one at a time.
  final _sweeper = SerialChain();

  /// Groups being deleted: nothing new goes in meanwhile.
  final _sealed = <String>{};

  /// The owner mark of each claimed group, to write it back with the folder.
  final _owners = <String, String>{};

  /// Runs claims and deletions of whole groups one at a time.
  final _groupChain = SerialChain();

  /// Keeps a claim from seeing a folder whose mark is still being written.
  final _marks = SerialChain();

  bool get enabled => _scanned && _lock != null && !_closed;

  /// The size limit; zero turns storing off.
  int get capBytes => _cap;

  /// One event after the stored songs or their bytes changed.
  Stream<void> get changes => _changes.stream;

  /// Bytes stored by the current copies.
  int get totalBytes =>
      _slots.values.fold(0, (sum, s) => sum + (s.current?.bytes ?? 0));

  Future<void> _at(String step) => _pause?.call(step) ?? Future.value();

  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
  }

  String _code() => [
    for (var i = 0; i < 16; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  String _path(_Slot s, String suffix) =>
      p.join(root.path, s.group, '${s.item}.$suffix');

  File _data(StreamCopy c) => File(_path(c._slot, '${c.code}.data'));

  _Slot _slot(String group, String item) =>
      _slots.putIfAbsent('$group/$item', () => _Slot(group, item));

  Future<void> _open() async {
    final lock = await StreamStoreLock.acquire(root, _code());
    if (lock == null) return;
    _lock = lock;
    try {
      await _at('scan');
      for (final found in await scanStreamStore(root)) {
        final slot = _slot(found.group, found.item);
        slot.current = StreamCopy._(
          slot,
          found.entry.code,
          found.entry.info,
          found.entry.ranges,
          found.lastUsed,
          padding: found.entry.padding,
        ).._live = true;
      }
      _scanned = true;
      _changed();
      _scheduleUpkeep(askSpace: true);
    } on FileSystemException catch (e) {
      _log.warning('stream cache scan failed: ${e.osError?.errorCode}');
      _lock = null;
      await lock.release();
    }
  }

  /// Whether the folder is still ours. When it is not, everything known about
  /// it is forgotten and the lock is tried once more; the caller's own step
  /// still counts as refused.
  Future<bool> _own() async {
    final lock = _lock;
    if (lock != null && await lock.stillMine()) return true;
    // Another caller may have replaced the lock while this one was reading.
    if (lock != null && identical(lock, _lock)) {
      _recovering = _home.run(() => _recover(lock));
    }
    await _recovering;
    return false;
  }

  Future<void> _recover(StreamStoreLock old) async {
    _lock = null;
    _scanned = false;
    for (final slot in _slots.values) {
      final copy = slot.current;
      slot.current = null;
      slot.blocked = false;
      if (copy == null) continue;
      copy._dead = true;
      // Queued, not awaited: the caller may be running on this very chain.
      unawaited(slot.chain.run(copy._closeWriter));
    }
    await old.release();
    await _open();
    _changed();
  }

  /// The current copy of a song, or null.
  StreamCopy? lookup(StreamKey key) {
    final copy = _slots[key._id]?.current;
    return enabled && copy != null && copy._live ? copy : null;
  }

  /// The song's copy when it holds the whole file and may be played: a limit
  /// of zero plays nothing from here.
  StreamCopy? whole(StreamKey key) {
    final copy = _cap > 0 ? lookup(key) : null;
    return copy != null && copy.complete ? copy : null;
  }

  /// Copy code to `tracks.uid` of every song [whole] would answer.
  Map<String, String> wholeSongs() => {
    if (enabled && _cap > 0)
      for (final slot in _slots.values)
        if (slot.current case final copy? when copy._live && copy.complete)
          copy.code: copy.info.trackUid,
  };

  /// [ready], but no longer than [limit]. At once when there is nothing to
  /// wait for.
  Future<void> scanned(
    Timer Function(Duration, void Function()) timer,
    Duration limit,
  ) async {
    if (_scanned || _cap <= 0) return;
    final late = Completer<void>();
    final wait = timer(limit, late.complete);
    try {
      await Future.any([ready, late.future]);
    } finally {
      wait.cancel();
    }
  }

  /// Drops the song's copy, if any, and starts an empty one. Null when the
  /// store cannot take it; a call that finds the folder lost is one of those.
  Future<StreamCopy?> create(StreamKey key, StreamEntryInfo info) async {
    if (!enabled || info.total <= 0 || _cap <= 0) return null;
    if (_full) await _upkeep(askSpace: true);
    final slot = _slot(key.group, key.item);
    // The store may have been closed during that wait.
    if (!enabled || _full || slot.blocked || _sealed.contains(key.group)) {
      return null;
    }
    // No await up to the last step: the order on the chain is the order of
    // calls, and a later drop finds this copy.
    unawaited(_retire(slot));
    final copy = StreamCopy._(
      slot,
      _code(),
      info,
      ByteRanges(),
      DateTime.now(),
    );
    slot.current = copy;
    await slot.chain.run(() => _createData(copy));
    if (copy._live && !copy._dead) return copy;
    if (identical(slot.current, copy)) slot.current = null;
    copy._dead = true;
    return null;
  }

  /// Forgets the song at once and deletes its files in order. False when they
  /// may still be there.
  Future<bool> drop(StreamKey key) =>
      _delete(() => _retire(_slot(key.group, key.item)));

  /// [drop], but only while [copy] is still the song's copy, so a late playback
  /// cannot drop the one that replaced it.
  Future<bool> dropCopy(StreamCopy copy) => _delete(() {
    // By code: a folder taken back is scanned into new objects.
    if (copy._slot.current?.code != copy.code) return Future.value(true);
    return _retire(copy._slot);
  });

  /// Runs a deletion once the opening scan is done, and once more if it found
  /// the folder lost and took it back. False when the store is off or closed,
  /// or something stayed.
  Future<bool> _delete(Future<bool> Function() work) async {
    for (var turn = 0; turn < 2; turn++) {
      if (!enabled) {
        await ready;
        await _recovering;
        if (!enabled) break;
      }
      final lock = _lock;
      final done = await work();
      // With the folder taken back meanwhile, the new scan may show the song
      // again, whatever the work reported.
      if (identical(lock, _lock)) return done;
    }
    return false;
  }

  /// The JSON goes first: from then on a crash leaves only files the next
  /// scan deletes, and no JSON ever describes another copy's bytes.
  Future<bool> _retire(_Slot slot) async {
    final old = slot.current;
    old?._dead = true;
    slot.current = null;
    final (entry, data) = await (
      slot.chain.run(() => _deleteEntry(slot)),
      slot.chain.run(() => _deleteData(old)),
    ).wait;
    return entry && data;
  }

  Future<bool> _deleteEntry(_Slot slot) async {
    await _at('drop.json');
    if (!await _own()) return false;
    try {
      await File(_path(slot, 'json')).delete();
    } on PathNotFoundException {
      // Never committed.
    } on FileSystemException catch (e) {
      _log.warning('stream cache entry stays: ${e.osError?.errorCode}');
      slot.blocked = true;
      return false;
    }
    slot.blocked = false;
    return true;
  }

  Future<bool> _deleteData(StreamCopy? old) async {
    await _at('drop.data');
    if (old == null) return true;
    var gone = true;
    await old._closeWriter();
    try {
      await _data(old).delete();
    } on PathNotFoundException {
      // Already gone.
    } on FileSystemException catch (e) {
      // The next scan deletes it.
      _log.warning('stream cache data stays: ${e.osError?.errorCode}');
      gone = false;
    }
    _changed();
    return gone;
  }

  Future<void> _createData(StreamCopy copy) async {
    await _at('create');
    if (copy._dead || copy._slot.blocked || !await _own()) return;
    try {
      await _makeGroup(copy._slot.group);
      await _data(copy).create(exclusive: true);
      copy._live = true;
    } on FileSystemException catch (e) {
      _log.warning('stream cache create failed: ${e.osError?.errorCode}');
    }
  }

  /// Creates the folder of [group] and, if it was claimed, its owner mark.
  Future<void> _makeGroup(String group) => _marks.run(() async {
    final dir = Directory(p.join(root.path, group));
    await dir.create();
    final owner = _owners[group];
    if (owner == null) return;
    await _at('mark');
    final mark = File(p.join(dir.path, '.group'));
    if (!await mark.exists()) await mark.writeAsString(owner, flush: true);
  });

  bool _accepts(StreamCopy copy) =>
      enabled && _cap > 0 && !_full && !copy._dead && !copy._failed;

  /// Queues [bytes] for [offset]; false when they will not be stored. Never
  /// waits for the disk. The caller must not change [bytes] afterwards.
  bool write(StreamCopy copy, int offset, Uint8List bytes) {
    final end = offset + bytes.length;
    if (!_accepts(copy) || offset < 0 || end > copy.info.total) return false;
    if (copy.ranges.missing(offset, end).isEmpty) return false;
    return _queue(copy, bytes.length, () => _write(copy, offset, bytes));
  }

  /// One slot of a flattened stream: [segment] and [free] at [start], the rest
  /// up to [end] a hole that reads as zeros. The slot is marked present only
  /// once both are written. A slot stored already is compared instead: other
  /// bytes are another file, so the copy is dropped. So is one whose bytes on
  /// disk would pass [limit].
  bool writeSlot(
    StreamCopy copy,
    int start,
    Uint8List segment,
    Uint8List free,
    int end, {
    required int limit,
  }) {
    final used = start + segment.length + free.length;
    if (!_accepts(copy) || start < 0 || used > end || end > copy.info.total) {
      return false;
    }
    return _queue(
      copy,
      segment.length,
      () => _writeSlot(copy, start, segment, free, end, limit),
    );
  }

  bool _queue(StreamCopy copy, int length, Future<void> Function() work) {
    // Taking each piece that fits again would keep every other one; a slow
    // disk is to leave one large hole, not many small ones.
    if (_pending <= maxPendingBytes ~/ 2) _backlogged = false;
    if (_backlogged || _pending + length > maxPendingBytes) {
      _backlogged = true;
      return false;
    }
    _pending += length;
    unawaited(
      copy._slot.chain.run(() async {
        try {
          await work();
        } finally {
          _pending -= length;
        }
      }),
    );
    return true;
  }

  /// The start of the file, held by the caller since it checked the format:
  /// taken once per copy and not counted against the queue limit.
  bool writeHead(StreamCopy copy, Uint8List bytes) {
    final length = bytes.length;
    if (!_accepts(copy) || copy._headTaken) return false;
    if (length > maxHeadBytes || length > copy.info.total) return false;
    copy._headTaken = true;
    unawaited(copy._slot.chain.run(() => _write(copy, 0, bytes)));
    return true;
  }

  /// The handle of this copy's own file, or null after dropping a copy whose
  /// file no longer holds what it should.
  Future<RandomAccessFile?> _writerOf(StreamCopy copy) async {
    if (copy._writer case final writer?) return writer;
    // Opening for append would recreate a file the system cleared, as holes.
    if (!await _sound(copy)) return null;
    return copy._writer = await _data(copy).open(mode: FileMode.append);
  }

  Future<bool> _sound(StreamCopy copy) async {
    final file = _data(copy);
    final stat = await file.stat();
    if (stat.type == FileSystemEntityType.file &&
        stat.size >= copy.ranges.end) {
      return true;
    }
    _discard(copy);
    return false;
  }

  /// Drops [copy] from inside its own chain, unless it was replaced already.
  void _discard(StreamCopy copy) {
    final slot = copy._slot;
    if (identical(slot.current, copy)) {
      unawaited(_home.run(() => _retire(slot)));
    }
  }

  Future<void> _write(StreamCopy copy, int offset, Uint8List bytes) async {
    try {
      await _at('write');
      if (copy._dead || copy._failed || _cap <= 0) return;
      final writer = await _writerOf(copy);
      if (writer == null) return;
      for (final (from, to) in copy.ranges.missing(
        offset,
        offset + bytes.length,
      )) {
        // Append mode in Dart only starts at the end; positions are honoured.
        await writer.setPosition(from);
        await writer.writeFrom(bytes, from - offset, to - offset);
        copy.ranges.add(from, to);
        copy._uncommitted += to - from;
        _sinceSpaceCheck += to - from;
      }
    } on FileSystemException catch (e) {
      // A full disk ends the caching of this song, never the playback.
      _log.warning('stream cache write failed: ${e.osError?.errorCode}');
      copy._failed = true;
    }
    await _wrote(copy);
  }

  Future<void> _writeSlot(
    StreamCopy copy,
    int start,
    Uint8List segment,
    Uint8List free,
    int end,
    int limit,
  ) async {
    try {
      await _at('write');
      if (copy._dead || copy._failed || _cap <= 0) return;
      final writer = await _writerOf(copy);
      if (writer == null) return;
      final used = segment.length + free.length;
      if (copy.ranges.missing(start, end).isEmpty) {
        await writer.setPosition(start);
        final stored = await writer.read(used);
        if (stored.length != used ||
            !listEquals(
              Uint8List.sublistView(stored, 0, segment.length),
              segment,
            ) ||
            !listEquals(Uint8List.sublistView(stored, segment.length), free)) {
          _discard(copy);
        }
        return;
      }
      if (copy.bytes + used > limit) return _discard(copy);
      // The full length from the first slot on: a hole at the end of the file
      // would otherwise read short.
      if (await writer.length() < copy.info.total) {
        await writer.truncate(copy.info.total);
      }
      await writer.setPosition(start);
      await writer.writeFrom(segment);
      await writer.writeFrom(free);
      copy.ranges.add(start, end);
      copy._padding += end - start - used;
      copy._uncommitted += used;
      _sinceSpaceCheck += used;
    } on FileSystemException catch (e) {
      _log.warning('stream cache write failed: ${e.osError?.errorCode}');
      copy._failed = true;
    }
    await _wrote(copy);
  }

  /// Commits and keeps within the limits after new bytes.
  Future<void> _wrote(StreamCopy copy) async {
    // A whole song at once: the app may be killed before the next one plays.
    if (copy._uncommitted >= commitEveryBytes ||
        (copy._uncommitted > 0 && copy.ranges.covers(copy.info.total))) {
      await _commit(copy);
    }
    final askSpace = _sinceSpaceCheck >= spaceCheckEveryBytes;
    if (askSpace) _sinceSpaceCheck = 0;
    if (askSpace || totalBytes > _cap) _scheduleUpkeep(askSpace: askSpace);
  }

  /// Flushes the data, then replaces the entry file.
  Future<void> commit(StreamCopy copy) =>
      copy._slot.chain.run(() => _commit(copy));

  /// Commits and closes the write handle: the end of a playback.
  Future<void> closeCopy(StreamCopy copy) => copy._slot.chain.run(() async {
    await _commit(copy);
    await copy._closeWriter();
  });

  Future<void> _commit(StreamCopy copy) async {
    final slot = copy._slot;
    if (copy._dead || !copy._live || slot.blocked || copy.ranges.length == 0) {
      return;
    }
    final temp = File(_path(slot, '${copy.code}.tmp'));
    try {
      await _at('commit.flush');
      await copy._writer?.flush();
    } on FileSystemException catch (e) {
      // A later flush may report success for pages that are already lost, so
      // this copy must never be published.
      _log.warning('stream cache flush failed: ${e.osError?.errorCode}');
      _discard(copy);
      return;
    }
    // Before anything is written: the folder may be gone, or someone else's.
    if (!await _own() || copy._dead) return;
    var renamed = false;
    try {
      await StreamEntryFile(
        code: copy.code,
        info: copy.info,
        ranges: copy.ranges,
        padding: copy.padding,
      ).write(temp);
      await _at('commit.rename');
      if (await _own() && !copy._dead) {
        await temp.rename(_path(slot, 'json'));
        renamed = true;
        copy._uncommitted = 0;
        _changed();
      }
    } on FileSystemException catch (e) {
      _log.warning('stream cache commit failed: ${e.osError?.errorCode}');
    }
    if (!renamed) {
      try {
        await temp.delete();
      } on FileSystemException {
        // Never written, or the next scan deletes it.
      }
    }
  }

  /// Opens the read handle of one playback and marks the song used. The
  /// handle stays good if the files are deleted later.
  Future<StreamReader?> openReader(StreamCopy copy) =>
      copy._slot.chain.run(() async {
        if (!enabled || copy._dead) return null;
        try {
          if (!await _sound(copy)) return null;
          final file = await _data(copy).open();
          copy._lastUsed = DateTime.now();
          try {
            await _data(copy).setLastModified(copy._lastUsed);
          } on FileSystemException catch (e) {
            // Only the eviction order after a restart is affected.
            _log.fine('stream cache touch failed: ${e.osError?.errorCode}');
          }
          return StreamReader._(copy, file);
        } on FileSystemException catch (e) {
          _log.warning('stream cache open failed: ${e.osError?.errorCode}');
          return null;
        }
      });

  /// Completes when all queued disk work is done.
  Future<void> settle() async {
    Future<void> songs() async {
      for (final slot in _slots.values.toList()) {
        await slot.chain.whenIdle();
      }
    }

    await _groupChain.whenIdle();
    await songs();
    await _sweeper.whenIdle();
    await songs();
  }

  /// Commits what is open and gives the folder up. No new work is taken from
  /// the moment it is called.
  Future<void> close() async {
    _closed = true;
    await ready;
    await _recovering;
    await _groupChain.whenIdle();
    await _sweeper.whenIdle();
    for (final slot in _slots.values.toList()) {
      await slot.chain.run(() async {
        final copy = slot.current;
        if (copy == null) return;
        await _commit(copy);
        await copy._closeWriter();
      });
    }
    await _lock?.release();
    _lock = null;
    await _changes.close();
  }
}
