import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../../foundation/result.dart';
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/net/plugin_http_stream.dart';
import '../../../plugins/domain/net/cancel_token.dart';
import 'answer_validity.dart';
import 'attempt.dart';
import 'playthrough.dart';
import 'playthroughs.dart';
import 'proxy_refusal.dart';
import 'pump_budget.dart';
import 'pump_recover.dart';
import 'remote_failure_map.dart';
import 'silence_deadline.dart';
import 'stream_refresh.dart';
import 'upstream_chunk.dart';

part 'pump_read.dart';

final _log = Logger('online.proxy');

/// The upstream side of one body: opens closed chunks and reads them.
///
/// It owns the body's [token] (linked to the playthrough's by the pump) and
/// the one open handle. Every `await` is followed by a [gone] check: a handle
/// that arrives after the body ended is closed. A failed try is *returned* as
/// a [Setback]; [PumpRecover] decides what follows. Only the lock, drop and
/// removed-source checks end the body from here ([cut]).
class PumpSource {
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

  final Playthroughs _hub;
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
  PluginHttpStreamHandle? _handle;

  /// The answer generation of the open handle's request.
  int _gen = 0;
  int _sinceProgress = 0;

  RemoteFailure refusal(ProxyRefusal why) => failureOfRefusal(
    why,
    installId: _p.installId,
    sourceName: _hub.installs.nameOf(_p.installId) ?? '',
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

  Setback _setback(RemoteFailure f, int gen, {bool transient = false}) =>
      Setback(f, gen: gen, transient: transient, spent: _budget.spent);

  /// Starts a background refresh when the answer is near its expiry. The
  /// open goes on at once with the current answer.
  void _refreshEarly() {
    final refresh = _p.refresh;
    final answer = _p.answer;
    final now = _hub.clock.now();
    // An answer past its expiry is renewed by the 403 it will get, urgent.
    if (refresh == null ||
        answer == null ||
        expired(answer, now) ||
        !earlyDue(_p.validUntil, now)) {
      return;
    }
    final limits = _hub.limits;
    unawaited(
      refresh
          .refresh(
            RefreshCause.early,
            deadline: now.add(limits.resolveDeadline + limits.refreshReserve),
          )
          .then(
            (r) =>
                _log.fine('refresh early ${r.runtimeType} (${_p.installId})'),
          ),
    );
  }

  /// Opens `from..to` of the stream, after the lock check and with one
  /// request of the budget: the chunk, or why there is none ([Setback], or
  /// [AttemptOver] after a cut or when the body is over).
  Future<({ChunkOpen? chunk, Attempt? stop})> open(int from, int to) async {
    const over = (chunk: null, stop: AttemptOver());
    final gen0 = _p.answerGen;
    if (gone()) return over;
    if (deadline.left() <= Duration.zero) {
      return (
        chunk: null,
        stop: _setback(refusal(ProxyRefusal.timeout), gen0, transient: true),
      );
    }
    // A lock or a drop is recorded by the check itself.
    final servable = await deadline.within(_hub.servableNow(_p.url));
    if (gone()) return over;
    if (servable == null) {
      return (
        chunk: null,
        stop: _setback(refusal(ProxyRefusal.timeout), gen0, transient: true),
      );
    }
    if (!servable) {
      // Recorded already by the check, unless nothing was found wrong.
      final recorded = _hub.memory.of(_p.url);
      final known = recorded ?? _p.dead;
      cut(
        known ?? refusal(ProxyRefusal.gateUnavailable),
        record: recorded == null,
      );
      return over;
    }
    _refreshEarly();
    final view = _hub.installs.view(_p.installId);
    final answer = _p.answer;
    if (view == null || answer == null) {
      cut(refusal(ProxyRefusal.sourceRemoved));
      return over;
    }
    final gen = _p.answerGen;
    final origin = UpstreamTarget(answer.url, answer.headers);
    final result = await openChunk(
      from,
      to,
      start: _p.target ?? origin,
      origin: origin,
      site: view.site,
      client: _hub.http,
      limits: _hub.limits,
      cancel: token,
      deadline: deadline.cap(_hub.limits.chunkHeadDeadline),
      takeRequest: _budget.take,
      now: _hub.clock.now,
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
        // An answer adopted meanwhile has reset the target: keep that.
        if (_p.answerGen == gen) _p.target = o.target;
        _handle = o.handle;
        _gen = gen;
        return (chunk: o, stop: null);
      case Ok():
        return (
          chunk: null,
          stop: _setback(refusal(ProxyRefusal.badAnswer), gen),
        );
    }
  }
}
