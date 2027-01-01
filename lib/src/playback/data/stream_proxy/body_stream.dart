import 'dart:async';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../domain/remote_playback.dart';
import 'body_pace.dart';
import 'playthrough.dart';
import 'proxy_refusal.dart';
import 'pump_budget.dart';
import 'pump_recover.dart';
import 'pump_source.dart';
import 'silence_deadline.dart';
import 'stream_hub.dart';

export 'pump_budget.dart' show BodyCut;

final _log = Logger('online.proxy');

/// The server has no place for a body from [offset]. Recorded before the
/// `503`, so the player pauses instead of taking it for the end of the song.
void recordServerFull(StreamHub hub, Playthrough p, int offset) {
  final failure = RemoteFailure(
    RemoteFailureKind.busy,
    origin: p.origin,
    sourceName: hub.sourceName(p.origin),
  );
  hub.memory.record(p.url, failure, seq: p.seq);
  p.noteCut(offset);
}

/// The lifecycle of one response body fed by a playthrough: the stream, its
/// pause / resume / cancel, the never-listened guard, the cut and abort
/// paths, and the paced send. A subclass says what the body holds in [serve].
///
/// It reads only while it is listened to and not paused. A failure records
/// first, calls the playthrough's cut hook, then ends the stream with an
/// error, so the response ends short. The client leaving, or the playthrough
/// ending, ends it without a record of its own.
///
/// [src] belongs to every body: its token is the body's cancel token (linked
/// to the playthrough's, cancelled by [stop]) and it makes the refusals.
/// Both kinds of body recover through [recover] inside the one silence
/// [deadline] of the body; only [BodyPump] opens chunks through [src].
abstract class BodyStream with BodyPace {
  BodyStream(
    this.hub,
    this.p, {
    required int from,
    required this.end,
    this.onClosed,
  }) : _from = from,
       _pos = from,
       _cutsAtStart = p.cuts {
    _number = p.bodyStarted(from);
    deadline = SilenceDeadline(this);
    src = PumpSource(
      hub,
      p,
      gone: () => _stopped || p.ended,
      cut: cut,
      resumed: waitResumed,
      deadline: deadline,
      onProgress: () => recover.progress(),
      budget: bodyBudget(hub.limits, p.total, end - from + 1),
    );
    recover = PumpRecover(
      hub: hub,
      p: p,
      deadline: deadline,
      gone: () => _stopped || p.ended,
      cut: cut,
      pos: () => _pos,
      onExtra: () => grantExtraTry(),
    );
    _out = StreamController<List<int>>(
      onListen: () {
        _guard.cancel();
        unawaited(_run());
      },
      onPause: paused,
      onResume: () {
        resumed();
        // The wait of a paused client is no part of the unreachable span.
        p.noteSetback();
      },
      onCancel: stop,
    );
    startPace();
    _unlink = p.token.listen(src.token.cancel);
    _untrack = p.trackBody(_aborted);
    // A response that never listens would hold its place for ever.
    _guard = Timer(hub.limits.chunkHeadDeadline, () {
      stop();
      endShort();
    });
  }

  @override
  final StreamHub hub;
  final Playthrough p;

  /// The last byte offset of the body (inclusive).
  final int end;

  /// Called once, when the body is over (any way).
  final void Function()? onClosed;

  late final SilenceDeadline deadline;
  late final PumpSource src;
  late final PumpRecover recover;
  late final StreamController<List<int>> _out;
  late final void Function() _unlink;
  late final void Function() _untrack;
  late final Timer _guard;

  final int _from;

  /// This body among those of [p].
  late final int _number;

  /// [Playthrough.cuts] when this body started, or when it last began a
  /// request that upstream then answered (see [reached]).
  int _cutsAtStart;
  int _pos;

  /// Whether upstream answered a request of this body.
  bool _answered = false;

  /// Bytes sent from the stream cache.
  int _storedSent = 0;

  /// The next byte offset to send.
  int get pos => _pos;
  bool _stopped = false;

  /// Whether the body is over (stopped by any path).
  @override
  bool get stopped => _stopped;

  Stream<List<int>> get stream => _out.stream;

  /// A network event started an extra try: pay for it from a fresh part of
  /// the budget. 4 = one request plus every redirect hop it may follow, so
  /// the normal schedule keeps all the requests it had. The HLS body counts
  /// its own budget and overrides this.
  void grantExtraTry() => src.grant(1 + hub.limits.maxRedirects);

  /// Sends the body (through [send]) and returns when it is all sent or the
  /// source stopped; the caller closes the stream.
  Future<void> serve();

  /// Whether [serve] reached the end of the body.
  bool get whole;

  @override
  void emit(Uint8List piece) {
    _out.add(piece);
    _pos += piece.length;
    // Clear rule: a cut record goes when a body sends past the cut point and
    // upstream has answered a request that body began after the cut (its own
    // start counts). Bytes an older body already held at the cut prove
    // nothing, so they never clear it.
    final cutAt = p.cutAt;
    if (cutAt != null &&
        _cutsAtStart == p.cuts &&
        p.dead == null &&
        _from <= cutAt &&
        _pos > cutAt) {
      p.cutAt = null;
      hub.memory.clearCut(p.url, p.seq);
    }
  }

  /// Upstream answered a request this body began when [cuts] cuts were
  /// recorded: the network worked after those.
  void reached(int cuts) {
    _answered = true;
    if (cuts > _cutsAtStart) _cutsAtStart = cuts;
  }

  /// [send] for bytes read from the stream cache. They are no proof that the
  /// network works: they clear no older cut, and only past
  /// [ProxyLimits.storedFedBytes] is the song taken as started.
  Future<void> sendStored(Uint8List bytes) async {
    if (!_answered) _cutsAtStart = -1;
    await send(bytes);
    if (_stopped) return;
    _storedSent += bytes.length;
    if (_storedSent > hub.limits.storedFedBytes) p.noteFed();
  }

  /// Ends the work. Owner-initiated, so a read error that follows is ignored.
  void stop() {
    if (_stopped) return;
    _stopped = true;
    wake();
    src.abort();
    recover.stop();
    _guard.cancel();
    _unlink();
    _untrack();
    onClosed?.call();
  }

  void endShort() {
    if (_out.isClosed) return;
    if (_out.hasListener) _out.addError(const BodyCut());
    unawaited(_out.close());
  }

  void _announce(RemoteFailure failure) {
    _log.warning(
      'cut ${p.origin} ${failure.code ?? failure.kind.name} at $_pos',
    );
    try {
      p.onCut(p, _pos, failure);
    } on Object catch (e) {
      _log.warning('cut hook failed (${e.runtimeType})');
    }
  }

  /// The playthrough ended (drop, lock, last call gone, close), or a newer
  /// body took this one's place. Only for an ended playthrough the cut hook
  /// gets what was recorded for the URL; nothing is added.
  void _aborted() {
    if (_stopped) return;
    final failure = p.ended ? hub.memory.of(p.url) : null;
    if (failure != null) _announce(failure);
    stop();
    endShort();
  }

  /// Records [failure] (unless it was recorded already), tells the hook, then
  /// ends the body short.
  void cut(RemoteFailure failure, {bool record = true}) {
    if (_stopped) return;
    if (record) {
      hub.memory.record(p.url, failure, seq: p.seq);
      p.noteCut(_pos);
    }
    _announce(failure);
    stop();
    endShort();
  }

  Future<void> _run() async {
    if (_stopped) return;
    try {
      await serve();
      if (_stopped) return;
      final done = whole;
      stop();
      if (!done) return endShort();
      unawaited(_out.close());
      if (end >= p.total - 1) p.bodySentToEnd(_number);
      // The last byte of the file went out: an older cut is not the end of
      // the track any more.
      // Not by a body from before the latest cut: its bytes were buffered.
      if (end >= p.total - 1 && p.dead == null && _cutsAtStart == p.cuts) {
        hub.memory.clearCut(p.url, p.seq);
      }
    } on Object catch (e) {
      _log.warning('body failed (${e.runtimeType})');
      cut(src.refusal(ProxyRefusal.badAnswer));
    }
  }
}
