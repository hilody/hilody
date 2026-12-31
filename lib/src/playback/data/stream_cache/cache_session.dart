import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:logging/logging.dart';

import '../remote_open_coordinator.dart' show OpenClock;
import 'stream_entry_file.dart';
import 'stream_store.dart';

final _log = Logger('playback.stream_cache');

/// Everything the store holds for one playback. It lives on the playthrough,
/// since an opener is made anew for every chunk.
class CacheSession {
  CacheSession(
    this.store,
    this.key, {
    required this.trackUid,
    this.revision,
    this.sizeBytes,
    this.configSignature,
    this.mayKeep,
  }) {
    store.hold(key);
  }

  /// A longer file is not stored.
  static const maxFileBytes = 512 << 20;

  final StreamStore store;
  final StreamKey key;
  final String trackUid;
  final String? revision;
  final int? sizeBytes;
  final String? configSignature;

  /// Whether the source lets this song be kept; asked once the format is
  /// known. False, an error or no answer in time stores nothing.
  final Future<bool> Function()? mayKeep;

  StreamCopy? _copy;
  int? _total;

  /// Bytes that arrived before there is a copy to put them in; kept in memory
  /// so nothing touches the disk before the answer of [mayKeep].
  List<(int, Uint8List)>? _waiting;
  var _waitingBytes = 0;

  /// A piece did not fit: nothing after it is kept, so the copy gets one hole.
  var _waitingFull = false;

  /// Ends the wait for [mayKeep].
  void Function()? _stopAsking;
  Future<StreamReader?>? _reader;
  var _closed = false;
  var _broken = false;

  bool get closed => _closed;

  @visibleForTesting
  int get waitingBytes =>
      _waiting?.fold<int>(0, (sum, piece) => sum + piece.$2.length) ?? 0;

  /// The stored file could not be read: this playback cannot go on.
  bool get broken => _broken;

  /// Size of the file being stored; null when this playback stores nothing.
  int? get total => _total;

  /// Takes the stored copy of the song, when it is complete and its file
  /// opens.
  Future<bool> useStored() async {
    final copy = store.lookup(key);
    if (copy == null || !copy.ranges.covers(copy.info.total)) return false;
    final reader = await store.openReader(copy);
    if (reader == null) return false;
    if (_closed) {
      unawaited(reader.close());
      return false;
    }
    _copy = copy;
    _total = copy.info.total;
    _reader = Future.value(reader);
    return true;
  }

  /// Drops the copy taken by [useStored]: the song is opened from upstream.
  void discard() {
    if (_copy case final copy?) unawaited(store.dropCopy(copy));
    unawaited(_reader?.then((reader) => reader?.close()));
    _copy = null;
    _reader = null;
    _total = null;
    _broken = false;
  }

  /// Starts a copy for a stream whose format was checked on [head], the start
  /// of the file.
  Future<void> accept(
    Uint8List head, {
    required int total,
    required String format,
    required OpenClock clock,
    required Duration answerWithin,
  }) async {
    if (_closed || total > maxFileBytes || total > store.capBytes ~/ 2) return;
    _total = total;
    _waiting = [];
    final copy = await _newCopy(total, format, clock, answerWithin);
    final held = _waiting!;
    _waiting = null;
    if (copy == null) return;
    if (!_closed) {
      // Queued ahead of the writes, so a read never waits behind them.
      _reader = store.openReader(copy);
    }
    // A copy without its start could never be complete.
    if (_closed || !store.writeHead(copy, head)) {
      unawaited(store.dropCopy(copy));
      return;
    }
    _copy = copy;
    for (final (offset, bytes) in held) {
      store.write(copy, offset, bytes);
    }
  }

  Future<StreamCopy?> _newCopy(
    int total,
    String format,
    OpenClock clock,
    Duration answerWithin,
  ) async {
    final allowed = await _answer(clock, answerWithin);
    if (allowed != true || _closed) return null;
    return store.create(
      key,
      StreamEntryInfo(
        trackUid: trackUid,
        total: total,
        format: format,
        revision: revision,
        sizeBytes: sizeBytes,
        configSignature: configSignature,
      ),
    );
  }

  /// The answer of [mayKeep]; null when it failed or took too long.
  Future<bool?> _answer(OpenClock clock, Duration within) {
    final ask = mayKeep;
    if (ask == null) return Future.value(true);
    final out = Completer<bool?>();
    Timer? timer;
    void settle(bool? allowed) {
      timer?.cancel();
      if (!out.isCompleted) out.complete(allowed);
    }

    timer = clock.timer(within, () => settle(null));
    _stopAsking = () => settle(null);
    Future.sync(ask).then(
      (allowed) {
        // A refusal also covers what an earlier playback stored, even one
        // that comes after this playback stopped waiting.
        if (allowed == false) unawaited(store.drop(key));
        settle(allowed);
      },
      onError: (Object e) {
        _log.warning('stream cache keep check failed: ${e.runtimeType}');
        settle(null);
      },
    );
    return out.future;
  }

  /// The stored run holding [offset] and where it ends; null when that byte
  /// has to come from upstream.
  Future<({StreamReader reader, int end})?> storedAt(int offset) async {
    final end = _copy?.ranges.availableEnd(offset);
    if (end == null || _closed) return null;
    final reader = await _reader;
    return reader == null ? null : (reader: reader, end: end);
  }

  /// Where the next stored run after [offset] begins, or null.
  int? nextStored(int offset) => _copy?.ranges.nextStart(offset);

  /// Drops the copy whose file failed a read.
  void markBroken() {
    _broken = true;
    if (_copy case final copy?) unawaited(store.dropCopy(copy));
  }

  /// Offers bytes of the file for [offset]. Never waits for the disk.
  void add(int offset, Uint8List bytes) {
    final total = _total;
    if (total == null || _closed || offset >= total) return;
    final piece = offset + bytes.length <= total
        ? bytes
        : Uint8List.sublistView(bytes, 0, total - offset);
    if (_copy case final copy?) {
      store.write(copy, offset, piece);
    } else if (_waiting != null && !_waitingFull) {
      _waitingFull = _waitingBytes + piece.length > StreamStore.maxPendingBytes;
      if (_waitingFull) return;
      _waiting!.add((offset, piece));
      _waitingBytes += piece.length;
    }
  }

  /// The end of the playback: commits what was stored.
  void close() {
    if (_closed) return;
    _closed = true;
    // A skipped song must not hold its bytes until the source answers.
    _waiting?.clear();
    _stopAsking?.call();
    store.release(key);
    unawaited(_reader?.then((reader) => reader?.close()));
    if (_copy case final copy?) unawaited(store.closeCopy(copy));
  }
}
