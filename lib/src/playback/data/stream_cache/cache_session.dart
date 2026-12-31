import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:logging/logging.dart';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/async/serial_chain.dart';
import '../../../foundation/result.dart';
import '../../domain/remote_playback.dart';
import '../remote_open_coordinator.dart' show OpenClock;
import '../stream_proxy/upstream_opener.dart';
import 'stream_entry_file.dart';
import 'stream_store.dart';

final _log = Logger('playback.stream_cache');

/// Bytes on their way into a copy; with [slot], one slot of a flattened
/// stream (see [StreamStore.writeSlot]).
typedef _Piece = ({int at, Uint8List bytes, ({Uint8List free, int end})? slot});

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
    this.background,
  }) {
    store.hold(key);
  }

  /// A longer file is not stored.
  static const maxFileBytes = 512 << 20;

  /// How much of a stored copy is read again from upstream to see that both
  /// are still the same file.
  static const checkBytes = 64 << 10;

  /// A file short of no more than this is completed after its playback.
  static const fillBytes = 1 << 20;

  static const _fillWait = Duration(seconds: 15);

  /// The longest request of a download, so none holds a place at the server
  /// for a whole large file.
  static const _requestBytes = 8 << 20;

  /// How often a download flushes: below the store's queue limit, so that
  /// never fills up, and no oftener, since each one is a sync to disk.
  static const _flushBytes = 2 << 20;

  /// Songs being completed, so two playbacks of one do not both fetch it.
  static final _filling = <(StreamStore, String)>{};

  final StreamStore store;
  final StreamKey key;
  final String trackUid;
  final String? revision;
  final int? sizeBytes;
  final String? configSignature;

  /// Whether the source lets this song be kept; asked once the format is
  /// known. False, an error or no answer in time stores nothing.
  final Future<bool> Function()? mayKeep;

  /// The route's opener for work nobody waits for: low priority, and it
  /// reports nothing about the account or the song. Null: no such work.
  final UpstreamOpener? background;

  StreamCopy? _copy;
  int? _total;

  /// Bytes that arrived before there is a copy to put them in; kept in memory
  /// so nothing touches the disk before the answer of [mayKeep].
  List<_Piece>? _waiting;
  var _waitingBytes = 0;

  /// A piece did not fit: nothing after it is kept, so the copy gets one hole.
  var _waitingFull = false;

  /// Ends the wait for [mayKeep].
  void Function()? _stopAsking;
  Future<StreamReader?>? _reader;
  Future<void>? _accepting;
  Future<void>? _closing;
  var _closed = false;
  var _broken = false;

  /// Checks against upstream run one at a time.
  final _checks = SerialChain();

  /// The copy an earlier playback left was looked for, and judged.
  var _looked = false;

  /// Nothing more goes into the copy; it can still be read.
  var _readOnly = false;

  /// A flattened stream: stored slot by slot as its segments arrive, never
  /// read by this playback and never completed by a download.
  var _slotted = false;

  /// The `ETag` of the file this playback stores, when one was sent.
  String? _etag;

  /// The answer generation of the link the stored bytes were checked
  /// against; 1 is the one the playback opened with.
  var _checkedGen = 1;

  /// Nothing more is read or stored in this playback.
  var _off = false;

  bool get closed => _closed;

  /// A flattened stream (see [acceptSlots]).
  bool get slotted => _slotted;

  /// The one download of [fill] ran to its end or failed.
  bool get fillTried => _fillTried;
  var _fillTried = false;

  /// The work [close] left behind: the copy committed, and completed if it
  /// was nearly whole.
  @visibleForTesting
  Future<void>? filled;

  @visibleForTesting
  int get waitingBytes =>
      _waiting?.fold<int>(0, (sum, piece) => sum + piece.bytes.length) ?? 0;

  /// This playback reads a copy an earlier one left.
  bool get adopted => _adopted;
  var _adopted = false;

  /// The stored file could not be read: this playback cannot go on.
  bool get broken => _broken;

  /// Size of the file being stored; null when this playback stores nothing.
  int? get total => _total;

  /// The stored copy of the song, when it was made under [configSignature].
  /// Any other stays on disk until a new one replaces it, and is never read.
  StreamCopy? get current {
    final copy = store.lookup(key);
    return copy?.info.configSignature == configSignature ? copy : null;
  }

  /// Drops a copy of another config, for a song that will not be stored again.
  void dropOutdated() {
    final copy = store.lookup(key);
    if (copy != null && copy.info.configSignature != configSignature) {
      unawaited(store.dropCopy(copy));
    }
  }

  /// Takes the stored copy of the song, when it is complete and its file
  /// opens.
  Future<bool> useStored() async {
    final copy = current;
    if (copy == null || !copy.ranges.covers(copy.info.total)) return false;
    final reader = await store.openReader(copy);
    if (reader == null) return false;
    if (_closed) {
      unawaited(reader.close());
      return false;
    }
    _copy = copy;
    _adopted = true;
    _total = copy.info.total;
    _reader = Future.value(reader);
    return true;
  }

  /// Whether [check] has to run before a request of answer generation [gen].
  bool needsCheck(int? gen) => !_closed && !_off && (_unread || _renewed(gen));

  bool get _unread => !_looked && _copy == null && _total == null;

  bool _renewed(int? gen) => gen != null && gen > _checkedGen;

  /// Takes the `ETag` of an answer: a strong one unlike the one before is
  /// another file, whatever its size.
  void seen(String? etag) {
    if (etag == null || _off) return;
    if (_etag == null) {
      _etag = etag;
    } else if (!etag.startsWith('W/') && etag != _etag) {
      _giveUp(drop: true);
    }
  }

  void _giveUp({required bool drop}) {
    _off = true;
    _total = null;
    _waiting?.clear();
    final copy = _copy;
    _copy = null;
    if (copy == null) return;
    unawaited(drop ? store.dropCopy(copy) : store.closeCopy(copy));
  }

  /// The source forbids keeping the song: nothing more of this playback is
  /// stored, and what was stored before is dropped.
  void forbid() {
    _giveUp(drop: false);
    unawaited(store.drop(key));
  }

  /// Before the first byte, takes the partial copy an earlier playback left,
  /// if upstream still sends the same bytes right before its first gap.
  /// Another file drops it. A track failure for those bytes leaves it unused,
  /// and a song that opens without it replaces it. Any other error is returned
  /// for the open to fail with. No error drops the copy.
  ///
  /// After the link was renewed ([gen]), the bytes before [start] are checked
  /// the same way before anything is added; when they cannot be, the playback
  /// leaves the store alone.
  Future<BodyResult<void>> check(
    UpstreamOpener upstream,
    UpstreamTarget target,
    int start, {
    required int? gen,
    required RemoteFailure short,
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  }) => _checks.run(() async {
    if (!needsCheck(gen)) return const Ok(null);
    if (cancel.isCancelled) return const Err(null);
    if (!_unread) {
      await _recheck(
        upstream,
        target,
        start,
        gen!,
        short: short,
        cancel: cancel,
        deadline: deadline,
        takeRequest: takeRequest,
      );
      return cancel.isCancelled ? const Err(null) : const Ok(null);
    }
    final copy = current;
    if (copy == null) {
      _looked = true;
      return const Ok(null);
    }
    final gap = copy.ranges.availableEnd(0) ?? 0;
    final reader = gap < checkBytes ? null : await store.openReader(copy);
    var same = false;
    if (reader != null) {
      final answer = await _fetchChecked(
        upstream,
        target,
        reader,
        gap - checkBytes,
        gap,
        gap,
        total: copy.info.total,
        etag: copy.info.etag,
        short: short,
        cancel: cancel,
        deadline: deadline,
        takeRequest: takeRequest,
      );
      switch (answer) {
        // A file that became shorter refuses the range as a track failure, but
        // so do a dead link and a broken answer, which prove nothing about it.
        case Err(:final error):
          unawaited(reader.close());
          if (error?.kind != RemoteFailureKind.track) return Err(error);
          if (_closed) return const Err(null);
          _looked = true;
          return const Ok(null);
        case Ok(:final value):
          same = value != null;
      }
    }
    // A refusal to store may have arrived with the answer just checked.
    if (_closed || _off) {
      unawaited(reader?.close());
      return _closed ? const Err(null) : const Ok(null);
    }
    _looked = true;
    // The check went over the current link.
    if (_renewed(gen)) _checkedGen = gen!;
    if (!same) {
      unawaited(reader?.close());
      unawaited(store.dropCopy(copy));
      return const Ok(null);
    }
    _copy = copy;
    _adopted = true;
    _total = copy.info.total;
    _etag = copy.info.etag;
    _reader = Future.value(reader);
    // Held back until the source is asked again, once the format is known.
    if (mayKeep != null) _waiting = [];
    return const Ok(null);
  });

  /// [_checkedGen] moves only once the verdict is in, so another body waits
  /// for it rather than using the store meanwhile.
  Future<void> _recheck(
    UpstreamOpener upstream,
    UpstreamTarget target,
    int start,
    int gen, {
    required RemoteFailure short,
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  }) async {
    final total = _total;
    final copy = _copy;
    if (total == null) {
      _checkedGen = gen;
      return;
    }
    // Still waiting for the source: there is nothing on disk to compare.
    if (copy == null) return _giveUp(drop: false);
    // Queued writes count as stored.
    await store.commit(copy);
    final from = copy.ranges.availableEnd(start) ?? start;
    // Nothing would be downloaded from here.
    if (from >= total) return;
    final reader = await _reader;
    if (reader == null ||
        from < checkBytes ||
        (copy.ranges.availableEnd(from - checkBytes) ?? 0) < from) {
      return _giveUp(drop: false);
    }
    final answer = await _fetchChecked(
      upstream,
      target,
      reader,
      from - checkBytes,
      from,
      from,
      total: total,
      etag: _etag,
      short: short,
      cancel: cancel,
      deadline: deadline,
      takeRequest: takeRequest,
    );
    // A body that left says nothing about the file: the next one asks.
    if (cancel.isCancelled || _closed) return;
    _checkedGen = gen;
    switch (answer) {
      case Err():
        _giveUp(drop: false);
      case Ok(value: null):
        _giveUp(drop: true);
      case Ok():
        break;
    }
  }

  /// Reads `[from, to)` from upstream and holds its start, up to [keep],
  /// against the stored bytes. The rest of the answer on a match; Ok(null)
  /// for another file.
  Future<BodyResult<Uint8List?>> _fetchChecked(
    UpstreamOpener upstream,
    UpstreamTarget target,
    StreamReader reader,
    int from,
    int keep,
    int to, {
    required int total,
    required String? etag,
    required RemoteFailure? short,
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  }) async {
    final stored = await reader.read(from, keep - from);
    if (stored == null) return const Ok(null);
    final got = await readRange(
      upstream,
      target,
      from,
      to,
      total: total,
      etag: etag,
      short: short,
      cancel: cancel,
      deadline: deadline,
      takeRequest: takeRequest,
    );
    return switch (got) {
      Err(:final error) => Err(error),
      Ok(:final value) => Ok(
        value != null &&
                listEquals(Uint8List.sublistView(value, 0, keep - from), stored)
            ? Uint8List.sublistView(value, keep - from)
            : null,
      ),
    };
  }

  /// Drops the copy this playback took from the store, whose start failed the
  /// format check.
  void discard() {
    if (_copy case final copy?) unawaited(store.dropCopy(copy));
    unawaited(_reader?.then((reader) => reader?.close()));
    _copy = null;
    _adopted = false;
    _reader = null;
    _total = null;
    _broken = false;
    _readOnly = false;
    _waiting = null;
    _waitingBytes = 0;
    _waitingFull = false;
  }

  /// Starts a copy for a stream whose format was checked on [head], the start
  /// of the file. A stream resumed from a copy keeps that one.
  Future<void> accept(
    Uint8List head, {
    required int total,
    required String format,
    required OpenClock clock,
    required Duration answerWithin,
  }) => _accepting = _accept(
    head,
    total: total,
    format: format,
    clock: clock,
    answerWithin: answerWithin,
  );

  Future<void> _accept(
    Uint8List head, {
    required int total,
    required String format,
    required OpenClock clock,
    required Duration answerWithin,
  }) async {
    if (_closed || _off) return;
    if (_copy != null) {
      if (_waiting != null) await _askForResumed(clock, answerWithin);
      return;
    }
    if (total > maxFileBytes || total > store.capBytes ~/ 2) {
      dropOutdated();
      return;
    }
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
    if (_closed || _off || !store.writeHead(copy, head)) {
      unawaited(store.dropCopy(copy));
      return;
    }
    _copy = copy;
    for (final piece in held) {
      _store(copy, piece);
    }
  }

  /// [accept] for a flattened stream of [total] bytes that starts with
  /// [header]: its segments follow through [addSlot]. A copy that starts the
  /// same is added to, any other is replaced.
  Future<void> acceptSlots(
    Uint8List header, {
    required int total,
    required String format,
    required OpenClock clock,
    required Duration answerWithin,
  }) => _accepting = _acceptSlots(
    header,
    total: total,
    format: format,
    clock: clock,
    answerWithin: answerWithin,
  );

  Future<void> _acceptSlots(
    Uint8List header, {
    required int total,
    required String format,
    required OpenClock clock,
    required Duration answerWithin,
  }) async {
    if (_closed || _off) return;
    // [total] is mostly padding, so no size limit here: the store holds the
    // limits against the bytes written.
    _slotted = true;
    _total = total;
    _waiting = [];
    var copy = await _sameStart(header, total, format);
    final fresh = copy == null;
    copy ??= await _newCopy(total, format, clock, answerWithin);
    final held = _waiting;
    _waiting = null;
    if (copy == null || held == null) return;
    if (_closed || _off || (fresh && !store.writeHead(copy, header))) {
      if (fresh) unawaited(store.dropCopy(copy));
      return;
    }
    _copy = copy;
    for (final piece in held) {
      _store(copy, piece);
    }
  }

  /// The stored copy of a flattened stream that starts with [header].
  Future<StreamCopy?> _sameStart(
    Uint8List header,
    int total,
    String format,
  ) async {
    final old = current;
    if (old == null || old.info.total != total || old.info.format != format) {
      return null;
    }
    final reader = await store.openReader(old);
    if (reader == null) return null;
    final stored = await reader.read(0, header.length);
    await reader.close();
    return listEquals(stored, header) ? old : null;
  }

  /// One slot as [StreamStore.writeSlot] takes it. Never waits for the disk.
  void addSlot(int start, Uint8List segment, Uint8List free, int end) {
    if (_total == null || _closed) return;
    _put((at: start, bytes: segment, slot: (free: free, end: end)));
  }

  /// The stream turned out to be another file: nothing of it is kept.
  void abandon() => _giveUp(drop: true);

  Future<void> _askForResumed(OpenClock clock, Duration within) async {
    final allowed = await _answer(clock, within);
    final held = _waiting;
    _waiting = null;
    if (allowed != true) _readOnly = true;
    final copy = _copy;
    if (allowed != true || _closed || copy == null || held == null) return;
    for (final piece in held) {
      _store(copy, piece);
    }
  }

  Future<StreamCopy?> _newCopy(
    int total,
    String format,
    OpenClock clock,
    Duration answerWithin,
  ) async {
    final allowed = await _answer(clock, answerWithin);
    if (allowed != true || _closed || _off) return null;
    return store.create(
      key,
      StreamEntryInfo(
        trackUid: trackUid,
        total: total,
        format: format,
        etag: _etag,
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
  Future<({StreamReader reader, int end, int total})?> storedAt(
    int offset,
  ) async {
    final end = _copy?.ranges.availableEnd(offset);
    final total = _total;
    if (end == null || total == null || _closed) return null;
    final reader = await _reader;
    return reader == null ? null : (reader: reader, end: end, total: total);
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
    if (total == null || _closed || _readOnly || offset >= total) return;
    final piece = offset + bytes.length <= total
        ? bytes
        : Uint8List.sublistView(bytes, 0, total - offset);
    _put((at: offset, bytes: piece, slot: null));
  }

  void _put(_Piece piece) {
    if (_waiting case final waiting?) {
      if (_waitingFull) return;
      _waitingFull =
          _waitingBytes + piece.bytes.length > StreamStore.maxPendingBytes;
      if (_waitingFull) return;
      waiting.add(piece);
      _waitingBytes += piece.bytes.length;
    } else if (_copy case final copy?) {
      _store(copy, piece);
    }
  }

  void _store(StreamCopy copy, _Piece piece) {
    if (piece.slot case (:final free, :final end)) {
      store.writeSlot(
        copy,
        piece.at,
        piece.bytes,
        free,
        end,
        // shortcut: a song past the limit is found out while it is written and
        // written again next time; remember it if that shows on a disk.
        limit: math.min(maxFileBytes, store.capBytes ~/ 2),
      );
    } else {
      store.write(copy, piece.at, piece.bytes);
    }
  }

  /// The end of the playback: commits what was stored, and fetches the last
  /// bytes while [complete] says so; it is asked again as they arrive, since
  /// the network may change meanwhile. Null fetches nothing.
  void close({bool Function()? complete}) {
    if (_closed) return;
    _closed = true;
    // Only what was checked, and may be added to, is completed.
    final patch =
        _waiting != null ||
            _slotted ||
            _readOnly ||
            _broken ||
            !(complete?.call() ?? false)
        ? null
        : background;
    // A skipped song must not hold its bytes until the source answers.
    _waiting?.clear();
    _stopAsking?.call();
    unawaited(_reader?.then((reader) => reader?.close()));
    if (_copy case final copy?) {
      final closing = _closing = store.closeCopy(copy);
      // Takes its own hold before this one is given up.
      final done = patch == null
          ? closing
          : _fill(
              patch,
              copy,
              closing,
              CancelToken(),
              atMost: fillBytes,
              goOn: complete,
            );
      filled = done;
      unawaited(done);
    }
    store.release(key);
  }

  /// Fetches all the stored copy lacks over [background], whether this
  /// playback is still open or not. One try: only a stop by [cancel] leaves
  /// another.
  Future<void> fill(CancelToken cancel) async {
    await _accepting;
    if (cancel.isCancelled) return;
    final copy = _copy;
    final upstream = background;
    if (copy != null &&
        upstream != null &&
        _waiting == null &&
        !_slotted &&
        !_readOnly &&
        !_broken) {
      await _fill(upstream, copy, _closing ?? store.commit(copy), cancel);
    }
    if (!cancel.isCancelled) _fillTried = true;
  }

  /// Fetches what [copy] lacks, unless that is more than [atMost]. Any failure
  /// keeps what arrived, and the store closing ends the work.
  Future<void> _fill(
    UpstreamOpener upstream,
    StreamCopy copy,
    Future<void> closing,
    CancelToken cancel, {
    int? atMost,
    bool Function()? goOn,
  }) async {
    final song = (store, '${key.group}/${key.item}');
    if (!_filling.add(song)) return closing;
    store.hold(key);
    final watch = store.changes.listen(null, onDone: cancel.cancel);
    StreamReader? reader;
    var fetching = false;
    try {
      // Queued writes count as stored.
      await closing;
      final total = copy.info.total;
      final lacking = total - copy.ranges.length;
      // With the cap at zero nothing fetched would be stored.
      if (store.capBytes <= 0 || copy.dead || cancel.isCancelled) return;
      if (lacking <= 0 || (atMost != null && lacking > atMost)) return;
      reader = await store.openReader(copy);
      if (reader == null) return;
      fetching = true;
      for (final (from, to) in copy.ranges.missing(0, total).toList()) {
        if (!await _fetchGap(upstream, copy, reader, from, to, cancel, goOn)) {
          return;
        }
      }
    } on Object catch (e) {
      _log.warning('stream cache fill failed: ${e.runtimeType}');
    } finally {
      // The next gap may look back at these bytes, and no way out of here may
      // leave the write handle open.
      if (fetching) await store.closeCopy(copy);
      await watch.cancel();
      await reader?.close();
      _filling.remove(song);
      store.release(key);
    }
  }

  /// Stores `[from, to)` of [copy] as it arrives, after the stored bytes right
  /// before it showed the file is still the same. False ends the download.
  Future<bool> _fetchGap(
    UpstreamOpener upstream,
    StreamCopy copy,
    StreamReader reader,
    int from,
    int to,
    CancelToken cancel,
    bool Function()? goOn,
  ) async {
    final back = math.max(0, from - checkBytes);
    // Without stored bytes right before it there is nothing to compare.
    if (from == 0 || (copy.ranges.availableEnd(back) ?? 0) < from) return false;
    final stored = await reader.read(back, from - back);
    if (stored == null) return false;
    Future<bool> another() async {
      await store.dropCopy(copy);
      return false;
    }

    final etag = copy.info.etag;
    var at = back;
    var unflushed = 0;
    while (at < to) {
      final opened = await upstream.open(
        UpstreamTarget(Uri(), const {}),
        at,
        math.min(to, at + _requestBytes) - 1,
        cancel: cancel,
        deadline: _fillWait,
      );
      final ChunkOpen chunk;
      switch (opened) {
        case Err(:final error):
          if (error != null) {
            _log.fine('stream cache fill stopped: ${error.kind.name}');
          }
          return false;
        case Ok(value: final ChunkOpen o):
          chunk = o;
        case Ok():
          return await another();
      }
      // Ends a read in flight at once.
      final unlink = cancel.listen(() => unawaited(chunk.handle.close()));
      try {
        if (cancel.isCancelled) return false;
        if (chunk.total != copy.info.total ||
            (etag != null && chunk.etag != null && chunk.etag != etag)) {
          return await another();
        }
        // A server that ignores ranges says nothing about the file.
        if (!chunk.handle.rangeHonoured) return false;
        if (chunk.start != at || chunk.end < at) return await another();
        final stop = math.min(chunk.end + 1, to);
        while (at < stop) {
          final read = await chunk.handle.read(
            maxBytes: math.min(64 << 10, stop - at),
            wait: _fillWait,
          );
          if (cancel.isCancelled || !store.enabled || goOn?.call() == false) {
            return false;
          }
          final UpstreamRead value;
          switch (read) {
            case Err():
              return false;
            case Ok(value: final v):
              value = v;
          }
          if (value.isIdle || value.done || value.bytes.isEmpty) return false;
          final n = math.min(value.bytes.length, stop - at);
          // What overlaps the stored bytes is compared, the rest written.
          final same = math.min(n, math.max(0, from - at));
          if (same > 0 &&
              !listEquals(
                Uint8List.sublistView(value.bytes, 0, same),
                Uint8List.sublistView(stored, at - back, at - back + same),
              )) {
            return await another();
          }
          if (same < n) {
            final piece = Uint8List.sublistView(value.bytes, same, n);
            if (!store.write(copy, at + same, piece)) return false;
            unflushed += n - same;
            if (unflushed >= _flushBytes) {
              await store.commit(copy);
              unflushed = 0;
            }
          }
          at += n;
        }
      } finally {
        unlink();
        await chunk.handle.close();
      }
    }
    await store.closeCopy(copy);
    return true;
  }
}
