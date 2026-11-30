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

/// The bytes `from..end` of one playthrough, as a stream for one response.
///
/// First the sniffed head (from memory, or fetched again and checked against
/// its digest), then closed upstream chunks. It reads only while it is
/// listened to and not paused. A failure records first, calls the
/// playthrough's cut hook, then ends the stream with an error, so the
/// response ends short. The client leaving, or the playthrough ending, ends
/// it without a record of its own.
class BodyPump {
  BodyPump(
    this._hub,
    this._p, {
    required int from,
    required this.end,
    this.onClosed,
  }) : _pos = from {
    _src = PumpSource(
      _hub,
      _p,
      gone: () => _stopped || _p.ended,
      cut: _cut,
      resumed: _waitResumed,
      budget: bodyBudget(_hub.limits, _p.total, end - from + 1),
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
      onCancel: _stop,
    );
    _unlink = _p.token.listen(_src.token.cancel);
    _untrack = _p.trackBody(_aborted);
    // A response that never listens would hold its place for ever.
    _guard = Timer(_hub.limits.chunkHeadDeadline, () {
      _stop();
      _endShort();
    });
  }

  final Playthroughs _hub;
  final Playthrough _p;
  final int end;

  /// Called once, when the body is over (any way).
  final void Function()? onClosed;

  late final PumpSource _src;
  late final StreamController<List<int>> _out;
  late final void Function() _unlink;
  late final void Function() _untrack;
  late final Timer _guard;
  Completer<void>? _waiter;
  int _pos;
  bool _paused = false;
  bool _stopped = false;

  Stream<List<int>> get stream => _out.stream;

  void _wake() {
    final w = _waiter;
    _waiter = null;
    w?.complete();
  }

  Future<void> _waitResumed() async {
    while (_paused && !_stopped) {
      await (_waiter = Completer<void>()).future;
    }
  }

  /// Ends the work. Owner-initiated, so a read error that follows is ignored.
  void _stop() {
    if (_stopped) return;
    _stopped = true;
    _wake();
    _src.abort();
    _guard.cancel();
    _unlink();
    _untrack();
    onClosed?.call();
  }

  void _endShort() {
    if (_out.isClosed) return;
    if (_out.hasListener) _out.addError(const BodyCut());
    unawaited(_out.close());
  }

  void _announce(RemoteFailure failure) {
    _log.info(
      'cut ${_p.installId} ${failure.code ?? failure.kind.name} at $_pos',
    );
    try {
      _p.onCut(_p.url, _pos, failure);
    } on Object catch (e) {
      _log.warning('cut hook failed (${e.runtimeType})');
    }
  }

  /// The playthrough ended (drop, lock, last call gone, close). The cut hook
  /// gets what was recorded for the URL; nothing is added.
  void _aborted() {
    if (_stopped) return;
    final failure = _hub.memory.of(_p.url);
    if (failure != null) _announce(failure);
    _stop();
    _endShort();
  }

  /// Records [failure] (unless it was recorded already), tells the hook, then
  /// ends the body short.
  void _cut(RemoteFailure failure, {bool record = true}) {
    if (_stopped) return;
    if (record) _hub.memory.record(_p.url, failure, seq: _p.seq);
    _announce(failure);
    _stop();
    _endShort();
  }

  Future<void> _run() async {
    if (_stopped) return;
    try {
      final head = _pos >= _p.headLength || await _serveHead();
      while (head && !_stopped && !_p.ended && _pos <= end) {
        if (!await _serveChunk()) break;
      }
      if (_stopped) return;
      final whole = _pos > end;
      _stop();
      if (!whole) return _endShort();
      unawaited(_out.close());
    } on Object catch (e) {
      _log.warning('body failed (${e.runtimeType})');
      _cut(_src.refusal(ProxyRefusal.badAnswer));
    }
  }

  /// Sends [bytes], a piece at a time, as fast as the client reads.
  Future<void> _send(Uint8List bytes) async {
    final read = _hub.limits.readBytes;
    for (var at = 0; at < bytes.length; at += read) {
      await _waitResumed();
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

  Future<bool> _serveHead() async {
    var bytes = _p.head;
    bytes ??= await _src.refetchHead();
    if (bytes == null || _stopped) return false;
    final from = _pos;
    final stop = math.min(_p.headLength, end + 1);
    await _send(Uint8List.sublistView(bytes, from, stop));
    // The first body that took the whole head frees it.
    if (!_stopped && from == 0 && stop == _p.headLength) _p.releaseHead();
    return !_stopped;
  }

  Future<bool> _serveChunk() async {
    final to = math.min(_pos + _hub.limits.chunkBytes - 1, end);
    final open = await _src.open(_pos, to);
    if (open == null) return false;
    final n = await _src.consume(open, to - _pos + 1, _send);
    _src.closeHandle();
    if (n == 0) _cut(_src.refusal(ProxyRefusal.badAnswer));
    return n > 0;
  }
}
