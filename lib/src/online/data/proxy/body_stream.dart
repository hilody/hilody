import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../../playback/domain/remote_playback.dart';
import 'playthrough.dart';
import 'playthroughs.dart';
import 'proxy_refusal.dart';
import 'pump_budget.dart';
import 'pump_source.dart';

export 'pump_budget.dart' show BodyCut;

final _log = Logger('online.proxy');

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
/// Only [BodyPump] opens chunks through it.
abstract class BodyStream {
  BodyStream(
    this.hub,
    this.p, {
    required int from,
    required this.end,
    this.onClosed,
  }) : _pos = from {
    src = PumpSource(
      hub,
      p,
      gone: () => _stopped || p.ended,
      cut: cut,
      resumed: waitResumed,
      budget: bodyBudget(hub.limits, p.total, end - from + 1),
    );
    _out = StreamController<List<int>>(
      onListen: () {
        _guard.cancel();
        unawaited(_run());
      },
      onPause: () => _paused = true,
      onResume: () {
        _paused = false;
        _wake();
      },
      onCancel: stop,
    );
    _unlink = p.token.listen(src.token.cancel);
    _untrack = p.trackBody(_aborted);
    // A response that never listens would hold its place for ever.
    _guard = Timer(hub.limits.chunkHeadDeadline, () {
      stop();
      endShort();
    });
  }

  final Playthroughs hub;
  final Playthrough p;

  /// The last byte offset of the body (inclusive).
  final int end;

  /// Called once, when the body is over (any way).
  final void Function()? onClosed;

  late final PumpSource src;
  late final StreamController<List<int>> _out;
  late final void Function() _unlink;
  late final void Function() _untrack;
  late final Timer _guard;
  Completer<void>? _waiter;

  int _pos;

  /// The next byte offset to send.
  int get pos => _pos;
  bool _paused = false;
  bool _stopped = false;

  /// Whether the body is over (stopped by any path).
  bool get stopped => _stopped;

  Stream<List<int>> get stream => _out.stream;

  /// Sends the body (through [send]) and returns when it is all sent or the
  /// source stopped; the caller closes the stream.
  Future<void> serve();

  /// Whether [serve] reached the end of the body.
  bool get whole;

  void _wake() {
    final w = _waiter;
    _waiter = null;
    w?.complete();
  }

  Future<void> waitResumed() async {
    while (_paused && !_stopped) {
      await (_waiter = Completer<void>()).future;
    }
  }

  /// Ends the work. Owner-initiated, so a read error that follows is ignored.
  void stop() {
    if (_stopped) return;
    _stopped = true;
    _wake();
    src.abort();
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
    _log.info(
      'cut ${p.installId} ${failure.code ?? failure.kind.name} at $_pos',
    );
    try {
      p.onCut(p.url, _pos, failure);
    } on Object catch (e) {
      _log.warning('cut hook failed (${e.runtimeType})');
    }
  }

  /// The playthrough ended (drop, lock, last call gone, close). The cut hook
  /// gets what was recorded for the URL; nothing is added.
  void _aborted() {
    if (_stopped) return;
    final failure = hub.memory.of(p.url);
    if (failure != null) _announce(failure);
    stop();
    endShort();
  }

  /// Records [failure] (unless it was recorded already), tells the hook, then
  /// ends the body short.
  void cut(RemoteFailure failure, {bool record = true}) {
    if (_stopped) return;
    if (record) hub.memory.record(p.url, failure, seq: p.seq);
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
    } on Object catch (e) {
      _log.warning('body failed (${e.runtimeType})');
      cut(src.refusal(ProxyRefusal.badAnswer));
    }
  }

  /// Sends [bytes], a piece at a time, as fast as the client reads.
  Future<void> send(Uint8List bytes) async {
    final read = hub.limits.readBytes;
    for (var at = 0; at < bytes.length; at += read) {
      await waitResumed();
      if (_stopped) return;
      final piece = Uint8List.sublistView(
        bytes,
        at,
        math.min(at + read, bytes.length),
      );
      _out.add(piece);
      _pos += piece.length;
      // Lets the client's pause arrive before the next piece.
      await Future<void>.delayed(Duration.zero);
    }
  }
}
