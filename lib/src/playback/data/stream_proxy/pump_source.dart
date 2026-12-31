import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../domain/remote_playback.dart';
import 'attempt.dart';
import 'cached_opener.dart';
import 'playthrough.dart';
import 'proxy_refusal.dart';
import 'pump_budget.dart';
import 'pump_recover.dart';
import 'silence_deadline.dart';
import 'stream_hub.dart';
import 'upstream_opener.dart';

part 'pump_admit.dart';
part 'pump_read.dart';

/// The upstream side of one body: opens closed chunks and reads them.
///
/// It owns the body's [token] (linked to the playthrough's by the pump) and
/// the one open handle. Every `await` is followed by a [gone] check: a handle
/// that arrives after the body ended is closed. A failed try is *returned* as
/// a [Setback]; [PumpRecover] decides what follows. Only the lock, drop and
/// removed-source checks end the body from here ([cut]).
class PumpSource {
  static const maxSequentialSkip = 32 * 1024 * 1024;
  PumpSource(
    this._hub,
    this._p, {
    required this.gone,
    required this.cut,
    required this.resumed,
    required this.deadline,
    required this.onProgress,
    required int budget,
  }) : _budget = RequestBudget(budget);

  final StreamHub _hub;
  final Playthrough _p;
  final bool Function() gone;
  final void Function(RemoteFailure failure, {bool record}) cut;

  /// Completes while the client is not pausing the body.
  final Future<void> Function() resumed;
  final SilenceDeadline deadline;

  /// Called when the body made progress (see [RequestBudget]).
  final void Function() onProgress;

  final token = CancelToken();
  final RequestBudget _budget;
  UpstreamBody? _handle;

  /// The answer generation of the open handle's request.
  int _gen = 0;
  int _sinceProgress = 0;

  RemoteFailure refusal(StreamRefusal why) => failureOfRefusal(
    why,
    origin: _p.origin,
    sourceName: _hub.sourceName(_p.origin),
  );

  /// Closes the handle and stops every request of this body.
  void abort() {
    token.cancel();
    closeHandle();
  }

  void closeHandle() {
    final h = _handle;
    _handle = null;
    if (h != null) unawaited(h.close());
  }

  /// Adds [n] requests to this body's budget.
  void grant(int n) => _budget.grant(n);

  Setback _setback(RemoteFailure f, int gen, {bool transient = false}) =>
      Setback(f, gen: gen, transient: transient, spent: _budget.spent);

  /// Opens `from..to` of the stream, after the lock check and with one
  /// request of the budget: the chunk, or why there is none ([Setback], or
  /// [AttemptOver] after a cut or when the body is over).
  Future<({ChunkOpen? chunk, Attempt? stop})> open(int from, int to) async {
    const over = (chunk: null, stop: AttemptOver());
    final stop = await admit();
    if (stop != null) return (chunk: null, stop: stop);
    final connection = _hub.connectionFor(_p);
    if (connection == null) {
      cut(refusal(ProxyRefusal.sourceRemoved));
      return over;
    }
    final gen = _p.answerGen;
    final session = _p.cacheSession;
    final opener = session == null
        ? connection.opener
        : CachedOpener(
            session,
            connection.opener,
            refusal(ProxyRefusal.badAnswer),
            gen: gen,
          );
    final result = await opener.open(
      _p.target ?? connection.target,
      from,
      to,
      cancel: token,
      deadline: deadline.cap(_hub.limits.chunkHeadDeadline),
      takeRequest: _budget.take,
    );
    if (gone()) {
      if (result case Ok(value: final ChunkOpen o)) unawaited(o.handle.close());
      return over;
    }
    switch (result) {
      case Err(:final error):
        if (error == null) return over;
        // The server a redirect led to may be gone: the next try asks the
        // stream URL again, which can lead to another one.
        if (_p.answerGen == gen) _p.target = null;
        return (chunk: null, stop: _setback(error, gen));
      case Ok(value: final ChunkOpen o):
        if (o.total != _p.total) {
          // The splice guard: another file would corrupt the body.
          unawaited(o.handle.close());
          return (
            chunk: null,
            stop: _setback(refusal(ProxyRefusal.sizeChanged), gen),
          );
        }
        if (!o.handle.rangeHonoured) {
          _p.sequential = true;
          if (from > maxSequentialSkip) {
            unawaited(o.handle.close());
            return (
              chunk: null,
              stop: Setback(
                refusal(SequentialRefusal.seekUnsupported),
                gen: gen,
                partial: true,
              ),
            );
          }
        }
        // An answer adopted meanwhile has reset the target: keep that.
        if (_p.answerGen == gen) _p.target = o.target;
        _handle = o.handle;
        _gen = gen;
        // A full GET runs to the end of the requested body, across chunk
        // boundaries. Its reader starts at zero even on a seek.
        return (
          chunk: o.handle.rangeHonoured
              ? o
              : ChunkOpen(
                  o.handle,
                  from,
                  o.total - 1,
                  o.total,
                  o.target,
                  etag: o.etag,
                  fromStore: o.fromStore,
                ),
          stop: null,
        );
      case Ok():
        return (
          chunk: null,
          stop: _setback(refusal(ProxyRefusal.badAnswer), gen),
        );
    }
  }
}
