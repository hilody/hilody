import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../foundation/async/cancel_token.dart';
import '../../domain/remote_origin.dart';
import '../../domain/remote_playback.dart';
import '../remote_open_coordinator.dart' show OpenClock;
import '../stream_cache/cache_session.dart';
import '../stream_cache/next_filler.dart';
import 'proxy_limits.dart';
import 'stream_renewal.dart';
import 'upstream_opener.dart';

/// Digest of a sniffed head. A head with a large cover takes hundreds of
/// milliseconds, so from 1 MiB on it is hashed away from the UI isolate.
Future<Digest> headDigestOf(Uint8List bytes) async => bytes.length < 1024 * 1024
    ? sha256.convert(bytes)
    : await Isolate.run(() => sha256.convert(bytes));

/// How the shared open of a playthrough ended.
sealed class OpenOutcome {
  const OpenOutcome();
}

final class OpenDone extends OpenOutcome {
  const OpenDone();
}

/// [failure] null = cancelled (the engine let go, or a drop that already
/// recorded its own failure): nothing to record.
final class OpenFailed extends OpenOutcome {
  const OpenFailed(this.failure);

  final RemoteFailure? failure;
}

/// What the proxy knows about one stream URL: one shared resolve, first
/// chunk and sniff, and the counts that decide how long it is served.
class Playthrough {
  Playthrough({
    required this.url,
    required this.origin,
    required this.gen,
    required this.itemId,
    required this.limits,
    required this.clock,
    required this.onCut,
    required this._onEnded,
  });

  final String url;
  final RemoteOrigin origin;

  /// Set by the route before the open, so the song is stored; null = not.
  CacheSession? cacheSession;

  /// Told of what changes who needs the network; null when nothing is
  /// downloaded ahead.
  NextFiller? filler;

  /// Served from the complete stored copy of the song.
  bool fromStore = false;
  final int gen;
  final String itemId;
  final ProxyLimits limits;
  final OpenClock clock;

  /// Called when a body of this playthrough is cut after [offset] bytes.
  final void Function(Playthrough p, int offset, RemoteFailure failure) onCut;
  final void Function(Playthrough) _onEnded;

  /// The shared open; completes once.
  final opened = Completer<OpenOutcome>();

  /// Stops every upstream request of this URL; cancelled when it ends.
  final token = CancelToken();

  String? format;
  int total = 0;

  /// An opener returned a full body for a range. A new body reopens at zero.
  bool sequential = false;

  UpstreamTarget? target;

  /// Which answer and [target] come from: 1 after the open, +1 on
  /// every adopted refresh. A chunk open remembers it, so a 403 on an older
  /// answer is told from one on the current answer.
  int answerGen = 0;

  /// Until when the answer is good, margin included; null = unknown.
  DateTime? validUntil;

  /// Set once the stream serves no more: no more upstream requests, and the
  /// next open begins a new playthrough. The failure's kind says whether the
  /// track is bad (a track failure) or only this stream is retired (busy).
  RemoteFailure? dead;

  /// Re-resolves the answer; null for a playthrough not opened yet.
  StreamRenewal? get refresh => null;

  void refreshEarly(DateTime now) {}
  void disposeSource() {}

  /// Calls waiting for the shared open, and completed calls not abandoned.
  int waiters = 0;
  int refs = 0;

  bool ended = false;

  /// Whether any body got a byte from upstream since the stream was last
  /// started. A kept window or segment is not upstream.
  bool fed = false;

  /// Whether a body of an HLS stream was given a segment (from upstream or
  /// from memory) since the last body that began at byte 0. False means the
  /// song is not open yet: the engine opens the file only with segment 0 in
  /// hand, so its own asking again is the retry and a body makes two tries.
  bool delivered = false;

  DateTime? _firstUnreachable;
  DateTime? _lastUnreachable;

  /// A body was asked of this stream.
  bool get played => _played;
  bool _played = false;

  /// The newest body got to the last byte of the file.
  bool get sentToEnd => _sentToEnd;
  bool _sentToEnd = false;
  int _newestBody = 0;

  /// The body [bodyStarted] numbered [body] sent the last byte of the file.
  void bodySentToEnd(int body) {
    if (body != _newestBody || ended) return;
    _sentToEnd = true;
    filler?.update();
  }

  /// A segment arrived from upstream. It feeds the stream only once a body
  /// has started: the segment fetched at open, before anything was played,
  /// is not proof that the network works now.
  void noteFetched() {
    if (_played) noteFed();
  }

  /// A body read a byte from upstream: the stream is alive.
  void noteFed() {
    fed = true;
    _firstUnreachable = _lastUnreachable = null;
  }

  /// A try failed because the network cannot be reached at all. Not counted
  /// once the stream was fed: a gap in mid-song is ridden out.
  void noteUnreachable() {
    if (fed) return;
    final now = clock.now();
    _firstUnreachable ??= now;
    _lastUnreachable = now;
  }

  /// A try failed some other way (refused, timeout, 5xx, a short read): the
  /// run of unreachable tries is over.
  void noteSetback() {
    _firstUnreachable = _lastUnreachable = null;
  }

  /// A body starts at [from]. From byte 0 of a stream that was fed it is a
  /// new play of the song (repeat): count from nothing again. A stream not
  /// yet fed keeps its times, so mpv asking again does not restart the count.
  int bodyStarted(int from) {
    _played = true;
    _sentToEnd = false;
    final body = ++_newestBody;
    // A download of this song stops before the body is served.
    filler?.update();
    if (from == 0) delivered = false;
    if (from == 0 && fed) {
      fed = false;
      _firstUnreachable = _lastUnreachable = null;
    }
    return body;
  }

  /// Not one byte came from upstream, and every try since the first was
  /// unreachable for at least [ProxyLimits.startLostAfter].
  bool get startLost {
    final first = _firstUnreachable;
    final last = _lastUnreachable;
    return !ended &&
        !fed &&
        first != null &&
        last != null &&
        last.difference(first) >= limits.startLostAfter;
  }

  /// The byte offset of the last cut of a body of this stream; see the clear
  /// rule in `BodyStream.emit`.
  int? cutAt;

  /// How many cuts bodies of this stream have recorded. A body remembers the
  /// count of the last request upstream answered for it.
  int cuts = 0;

  /// A failure was recorded with the stream at [offset].
  void noteCut(int offset) {
    cutAt = offset;
    cuts++;
  }

  /// The newest call that counted: failures found while serving are recorded
  /// in its episode, so a lock or removal is not replaced by a milder one.
  int seq = 0;

  /// Set before a deliberate cut: later read errors are ignored.
  bool closing = false;

  /// [end] cancelled the open before it finished (a drop, a close or the
  /// last waiter leaving): the caller recorded what it needed to.
  bool cancelledByUs = false;

  /// The head in hand was read from the stream cache.
  bool headFromStore = false;

  Uint8List? _head;
  Digest? _headDigest;
  int headLength = 0;
  Timer? _headTimer;
  final _bodies = <void Function()>{};

  /// The sniffed bytes, until released.
  Uint8List? get head => _head;

  /// Whether [bytes] are the bytes that were sniffed.
  Future<bool> headMatches(Uint8List bytes) async =>
      _headDigest != null &&
      bytes.length == headLength &&
      await headDigestOf(bytes) == _headDigest;

  /// [digest] is [headDigestOf] of [bytes].
  void setHead(Uint8List bytes, Digest digest) {
    _head = bytes;
    headLength = bytes.length;
    _headDigest = digest;
    _headTimer?.cancel();
    _headTimer = clock.timer(limits.headKeep, releaseHead);
  }

  /// Frees the head bytes; the length and digest stay.
  void releaseHead() {
    _head = null;
    _headTimer?.cancel();
    _headTimer = null;
  }

  /// Registers a way to cut an open body; returns the unregister function.
  void Function() trackBody(void Function() cut) {
    _bodies.add(cut);
    return () => _bodies.remove(cut);
  }

  int get openBodies => _bodies.length;

  /// Ends the oldest bodies until one more fits in [limit]: a client that left
  /// is not noticed before the next byte is written to it.
  void makeRoomForBody(int limit) {
    while (_bodies.length >= limit) {
      final oldest = _bodies.first;
      _bodies.remove(oldest);
      oldest();
    }
  }

  /// Stops the shared work without ending the playthrough.
  void cancelWork() {
    token.cancel();
  }

  /// Ends it: cuts bodies (nothing is recorded here), cancels every request,
  /// frees the head and leaves the registry. Idempotent.
  void end() {
    if (ended) return;
    ended = true;
    closing = true;
    cancelWork();
    if (!opened.isCompleted) {
      cancelledByUs = true;
      opened.complete(const OpenFailed(null));
    }
    final cuts = _bodies.toList();
    _bodies.clear();
    for (final cut in cuts) {
      cut();
    }
    releaseHead();
    filler?.gone(this);
    // A song nobody heard is completed only while downloading ahead may run.
    cacheSession?.close(complete: _played ? () => true : filler?.allowed);
    disposeSource();
    _onEnded(this);
  }

  @override
  String toString() => 'Playthrough';
}
