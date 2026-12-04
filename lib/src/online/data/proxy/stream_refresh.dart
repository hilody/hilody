import 'dart:async';

import 'package:logging/logging.dart';

import '../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/stream_answer.dart';
import '../run/streaming_run_client.dart';
import 'answer_validity.dart';
import 'install_view.dart';
import 'playthrough.dart';
import 'proxy_limits.dart';
import 'proxy_refusal.dart';
import 'refresh_result.dart';
import 'stream_resolve.dart';

export 'refresh_result.dart';

final _log = Logger('online.proxy');

/// The progressive adopt: the new answer's url is followed from the origin
/// at the next chunk (the splice guard checks the total there).
RefreshAdopt adoptProgressive(Playthrough p, String sourceName) =>
    (answer, deadline) async {
      if (answer.container == StreamContainer.hls) {
        return failureOfRefusal(
          ProxyRefusal.badAnswer,
          installId: p.installId,
          sourceName: sourceName,
        );
      }
      p.answer = answer;
      p.target = null;
      return null;
    };

/// Re-resolves the stream of one playthrough with `fresh`. Single flight:
/// callers during a run share it, each bounded by its own deadline. Every
/// run has its own [RunCancel], linked to the playthrough and unlinked when
/// it ends.
class StreamRefresh {
  StreamRefresh(
    this._p, {
    required this._runs,
    required this._installs,
    required this._clock,
    required this._limits,
    required this._adopt,
  });

  final Playthrough _p;
  final StreamingRunClient _runs;
  final InstallLookup _installs;
  final OpenClock _clock;
  final ProxyLimits _limits;
  final RefreshAdopt _adopt;

  Future<RefreshResult>? _flight;
  RefreshCause? _flightCause;
  int _reactive = 0;
  int _earlyGen = -1;

  /// Starts or joins the run. The result arrives by [deadline] at the latest
  /// (`noTime` when it passes; the shared run goes on for other callers).
  Future<RefreshResult> refresh(
    RefreshCause cause, {
    required DateTime deadline,
  }) async {
    if (_p.ended || _p.dead != null) {
      return const RefreshRefused(RefreshRefusal.ended);
    }
    final flight = _flight;
    if (flight != null) {
      final joinedEarly = _flightCause == RefreshCause.early;
      final shared = await _bounded(flight, deadline);
      // An early run that failed does not answer a 403: ask again, urgent.
      if (cause == RefreshCause.forbidden &&
          joinedEarly &&
          shared is RefreshFailed) {
        return refresh(cause, deadline: deadline);
      }
      return shared;
    }
    if (cause == RefreshCause.early) {
      if (_earlyGen == _p.answerGen) {
        return const RefreshRefused(RefreshRefusal.earlyDone);
      }
      _earlyGen = _p.answerGen;
    } else {
      if (_reactive >= _limits.refreshCap) {
        return const RefreshRefused(RefreshRefusal.capSpent);
      }
      _reactive++;
    }
    final left = deadline.difference(_clock.now());
    if (left < _limits.refreshReserve) {
      return const RefreshRefused(RefreshRefusal.noTime);
    }
    final started = _run(cause, deadline).whenComplete(() {
      _flight = null;
      _flightCause = null;
    });
    _flight = started;
    _flightCause = cause;
    return _bounded(started, deadline);
  }

  /// [shared] or `noTime` at [deadline], whichever comes first. Its timer
  /// is cancelled when it is no longer needed.
  Future<RefreshResult> _bounded(
    Future<RefreshResult> shared,
    DateTime deadline,
  ) {
    final out = Completer<RefreshResult>();
    final wait = deadline.difference(_clock.now());
    final timer = _clock.timer(wait.isNegative ? Duration.zero : wait, () {
      if (!out.isCompleted) {
        out.complete(const RefreshRefused(RefreshRefusal.noTime));
      }
    });
    shared.then((r) {
      timer.cancel();
      if (!out.isCompleted) out.complete(r);
    });
    return out.future;
  }

  Future<RefreshResult> _run(RefreshCause cause, DateTime deadline) async {
    final p = _p;
    final run = RunCancel();
    final unlink = p.token.listen(run.cancel);
    try {
      final view = _installs.view(p.installId);
      if (view == null || view.installedAt != p.gen) {
        return RefreshFailed(
          failureOfRefusal(
            ProxyRefusal.sourceRemoved,
            installId: p.installId,
            sourceName: view?.name ?? _installs.nameOf(p.installId) ?? '',
          ),
        );
      }
      final usable = deadline.difference(_clock.now()) - _limits.refreshReserve;
      final resolveFor = usable < _limits.resolveDeadline
          ? usable
          : _limits.resolveDeadline;
      final queueWait = usable < streamRunTimeout ? usable : streamRunTimeout;
      final resolved = await resolveStream(
        _runs,
        view,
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
          final failure = await _adopt(answer, deadline);
          if (p.ended || p.dead != null || p.token.isCancelled) {
            return const RefreshAbandoned();
          }
          if (failure != null) return RefreshFailed(failure);
          p.answerGen++;
          p.validUntil = validUntil(answer, _clock.now(), _limits.expiryMargin);
          return Refreshed(answer, p.answerGen);
      }
    } on Object catch (e) {
      _log.warning('A stream refresh threw (${e.runtimeType})');
      return RefreshFailed(
        failureOfRefusal(
          ProxyRefusal.gateUnavailable,
          installId: p.installId,
          sourceName: _installs.nameOf(p.installId) ?? '',
        ),
      );
    } finally {
      unlink();
    }
  }
}
