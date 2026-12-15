import 'dart:async';

import 'package:logging/logging.dart';

import '../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../playback/domain/remote_playback.dart' show RemoteFailure;
import '../../../foundation/result.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../run/streaming_run_client.dart';
import 'answer_validity.dart';
import 'install_view.dart';
import 'plugin_playthrough.dart';
import '../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../playback/data/stream_proxy/proxy_refusal.dart';
import 'refresh_bounded.dart';
import 'refresh_result.dart';
import 'stream_resolve.dart';

export 'refresh_adopt.dart';
export 'refresh_result.dart';

final _log = Logger('online.proxy');

/// Re-resolves the stream of one playthrough with `fresh`. Single flight:
/// callers share a run, each bounded by its own deadline. Every run has its
/// own [RunCancel], linked to the playthrough while it runs.
class StreamRefresh implements StreamRenewal {
  StreamRefresh(
    this._p, {
    required this._runs,
    required this._installs,
    required this._clock,
    required this._limits,
    required this._adopt,
    this._beforeUrgent,
  });

  final Playthrough _p;
  final StreamingRunClient _runs;
  final InstallLookup _installs;
  final OpenClock _clock;
  final ProxyLimits _limits;
  final RefreshAdopt _adopt;

  /// Runs before a forbidden refresh starts its urgent run.
  final void Function()? _beforeUrgent;

  Future<RefreshResult>? _flight;
  RefreshCause? _flightCause;
  RunCancel? _flightRun;
  int _reactive = 0;
  int _earlyGen = -1;

  /// Starts or joins the run; `noTime` at [deadline] (the run goes on).
  @override
  Future<RefreshResult> refresh(
    RefreshCause cause, {
    required DateTime deadline,
  }) async {
    if (_p.ended || _p.dead != null) {
      return const RefreshRefused(RefreshRefusal.ended);
    }
    final flight = _flight;
    // A 403 drops a background run for its own urgent one (if not refused).
    final dropsEarly =
        cause == RefreshCause.forbidden && _flightCause == RefreshCause.early;
    if (flight != null && !dropsEarly) {
      return boundedRefresh(flight, deadline, _clock, _gateDown);
    }
    // Refusals first: a refusal spends nothing, and cancels nothing.
    if (cause == RefreshCause.early) {
      if (_earlyGen == _p.answerGen) {
        return const RefreshRefused(RefreshRefusal.earlyDone);
      }
    } else if (_reactive >= _limits.refreshCap) {
      return const RefreshRefused(RefreshRefusal.capSpent);
    }
    if (deadline.difference(_clock.now()) < _limits.refreshReserve) {
      return const RefreshRefused(RefreshRefusal.noTime);
    }
    if (flight != null) {
      _flightRun?.cancel();
      _flight = null;
      _flightCause = null;
      _flightRun = null;
    }
    if (cause == RefreshCause.early) {
      _earlyGen = _p.answerGen;
    } else {
      _reactive++;
    }
    if (cause == RefreshCause.forbidden) _beforeUrgent?.call();
    final run = RunCancel();
    late final Future<RefreshResult> started;
    started = _run(cause, deadline, run).whenComplete(() {
      // A run dropped for a newer one must not clear the newer one.
      if (!identical(_flight, started)) return;
      _flight = null;
      _flightCause = null;
      _flightRun = null;
    });
    _flight = started;
    _flightCause = cause;
    _flightRun = run;
    return boundedRefresh(started, deadline, _clock, _gateDown);
  }

  RemoteFailure _gateDown() => failureOfRefusal(
    ProxyRefusal.gateUnavailable,
    installId: _p.installId,
    sourceName: _installs.nameOf(_p.installId) ?? '',
  );

  /// The install this playthrough belongs to, unless it was removed or
  /// installed again since the playthrough began.
  InstallView? _liveView() {
    final view = _installs.view(_p.installId);
    return view == null || view.installedAt != _p.gen ? null : view;
  }

  RefreshFailed _removed() => RefreshFailed(
    failureOfRefusal(
      ProxyRefusal.sourceRemoved,
      installId: _p.installId,
      sourceName:
          _installs.view(_p.installId)?.name ??
          _installs.nameOf(_p.installId) ??
          '',
    ),
  );

  Future<RefreshResult> _run(
    RefreshCause cause,
    DateTime deadline,
    RunCancel run,
  ) async {
    final p = _p;
    final unlink = p.token.listen(run.cancel);
    try {
      final first = _liveView();
      if (first == null) return _removed();
      final usable = deadline.difference(_clock.now()) - _limits.refreshReserve;
      final resolveFor = usable < _limits.resolveDeadline
          ? usable
          : _limits.resolveDeadline;
      final queueWait = usable < streamRunTimeout ? usable : streamRunTimeout;
      final resolved = await resolveStream(
        _runs,
        first,
        p.itemId,
        cancel: run,
        deadline: resolveFor,
        clock: _clock,
        fresh: true,
        urgent: cause == RefreshCause.forbidden,
        queueWait: queueWait,
      );
      if (p.ended || p.dead != null || p.token.isCancelled) {
        return const RefreshAbandoned();
      }
      switch (resolved) {
        case ResolveAbandoned():
          return const RefreshAbandoned();
        case ResolveFailed(:final failure):
          return RefreshFailed(failure);
        case ResolvedStream(:final answer):
          // A run dropped for a newer one never swaps its answer in.
          if (run.isCancelled) return const RefreshAbandoned();
          // The run can last seconds: an update meanwhile keeps the
          // generation but changes the hosts, so the adopt gets the view of
          // now.
          final now = _liveView();
          if (now == null) return _removed();
          final adopted = await _adopt(
            answer,
            view: now,
            deadline: deadline,
            cancel: run,
          );
          if (p.ended ||
              p.dead != null ||
              p.token.isCancelled ||
              run.isCancelled) {
            return const RefreshAbandoned();
          }
          switch (adopted) {
            case Err(error: null):
              return const RefreshAbandoned();
            case Err(:final error?):
              return RefreshFailed(error);
            case Ok(:final value):
              // The swap and the generation bump are one step.
              value();
              p.answerGen++;
              p.validUntil = validUntil(
                answer,
                _clock.now(),
                _limits.expiryMargin,
              );
              return Refreshed(answer, p.answerGen);
          }
      }
    } on Object catch (e) {
      _log.warning('A stream refresh threw (${e.runtimeType})');
      return RefreshFailed(_gateDown());
    } finally {
      unlink();
    }
  }
}
