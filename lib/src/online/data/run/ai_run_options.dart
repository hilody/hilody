import 'dart:async';

import 'package:logging/logging.dart';

import '../../../plugins/data/run/plugin_runner.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import '../../../plugins/domain/run/run_request.dart';
import '../../domain/failure/online_failure.dart';
import 'install_run_queue.dart';
import 'run_finish.dart';

final _log = Logger('online.run');

/// Maximum time [AiRunOptions.onStart] may take before timing out as `false`
/// (abandoned) and releasing the install queue slot.
const onStartTimeout = Duration(seconds: 5);

/// Optional per-call controls for AI source runs on `StreamingRunClient` and
/// `OnlineBrowseClient`. `null` is a run of the user: the default Online-tab
/// behaviour, with the plugin's signed-in session. An AI call must pass
/// options, so the parameter is required.
class AiRunOptions {
  const AiRunOptions({
    this.yieldsToPriority = false,
    this.maxWait,
    this.refreshAlbums = true,
    this.onStart,
    this.onFinish,
  });

  /// When true, any priority waiter (including a non-urgent prefetch) cuts
  /// this run once, and the retry wait is also bounded by [maxWait].
  final bool yieldsToPriority;

  /// Maximum time to wait in the per-install queue before failing `busy`.
  final Duration? maxWait;

  /// When false, skips the fire-and-forget album refresh in `finishOnlineRun`.
  final bool refreshAlbums;

  /// Awaited at the queue turn after the lock check and right before the
  /// post-gate lock recheck and `PluginRunner.run`. Bounded by
  /// [onStartTimeout]; returning `false`, throwing, timing out, or turn
  /// cancellation settles immediately as `OnlineAbandoned` without dispatching
  /// the runner or retrying.
  final Future<bool> Function(PluginRunRequest request)? onStart;

  /// Synchronous observer called with the raw [RunOutcome] right after
  /// `PluginRunner.run` returns. Must be synchronous (async closures are not
  /// awaited); thrown errors are caught and logged by type only without
  /// changing the run outcome or queue retry.
  final void Function(RunOutcome outcome)? onFinish;
}

/// Fail-closed check whether [installId] is currently locked by the Free rule.
/// Returns `false` when [lockedIds] is null (unconfigured in unit tests).
Future<bool> isInstallLocked(
  Future<Set<String>> Function()? lockedIds,
  String installId,
) async {
  if (lockedIds == null) return false;
  try {
    return (await lockedIds()).contains(installId);
  } on Object {
    return true;
  }
}

typedef _TurnOutcome = ({RunOutcome outcome, bool aborted});

Future<bool> _awaitOnStart(
  Future<bool> Function(PluginRunRequest request) onStart,
  PluginRunRequest request,
  RunCancel turn,
) {
  if (turn.isCancelled) return Future<bool>.value(false);
  final done = Completer<bool>();
  void finish(bool allowed) {
    if (!done.isCompleted) done.complete(allowed);
  }

  final timer = Timer(onStartTimeout, () => finish(false));
  final unlisten = turn.listen(() => finish(false));
  Future<bool>.sync(() => onStart(request))
      .then(finish, onError: (Object _) => finish(false));
  return done.future.whenComplete(() {
    timer.cancel();
    unlisten();
  });
}

/// Runs [request] on [queue] with optional fail-closed [lockedIds] check at
/// the turn (and again after [AiRunOptions.onStart]) and optional [aiOptions].
/// Handles `QueueWaitExceeded` as `busy` and `onStart` refusal/throw/timeout
/// as `OnlineAbandoned`.
Future<OnlineResult<T>> runQueuedOnline<T>({
  required InstallRunQueue queue,
  required PluginRunner runner,
  required String installId,
  required PluginRunRequest request,
  Future<Set<String>> Function()? lockedIds,
  RunCancel? cancel,
  AiRunOptions? aiOptions,
  required Future<OnlineResult<T>> Function(RunOutcome outcome) finish,
}) async {
  if (lockedIds != null && await isInstallLocked(lockedIds, installId)) {
    return OnlineFailed<T>(OnlineFailure(OnlineFailureKind.noScript));
  }
  final QueueResult<_TurnOutcome> result;
  try {
    result = await queue.run<_TurnOutcome>(
      installId,
      (turn) async {
        if (turn.isCancelled) {
          return (
            outcome: const RunCancelled(RunCancelReason.caller),
            aborted: false,
          );
        }
        // Checked again: the turn may come long after the first check.
        if (lockedIds != null) {
          if (await isInstallLocked(lockedIds, installId)) {
            return (
              outcome: const RunUnavailable(RunUnavailableReason.noScript),
              aborted: false,
            );
          }
          if (turn.isCancelled) {
            return (
              outcome: const RunCancelled(RunCancelReason.caller),
              aborted: false,
            );
          }
        }
        final onStart = aiOptions?.onStart;
        if (onStart != null) {
          final allowed = await _awaitOnStart(onStart, request, turn);
          if (!allowed || turn.isCancelled) {
            return (
              outcome: const RunCancelled(RunCancelReason.caller),
              aborted: true,
            );
          }
          // Recheck lock after the asynchronous gate (fail closed), then cancel.
          if (lockedIds != null) {
            if (await isInstallLocked(lockedIds, installId)) {
              return (
                outcome: const RunUnavailable(RunUnavailableReason.noScript),
                aborted: false,
              );
            }
            if (turn.isCancelled) {
              return (
                outcome: const RunCancelled(RunCancelReason.caller),
                aborted: false,
              );
            }
          }
        }
        final outcome = await runner.run(request, cancel: turn);
        final onFinish = aiOptions?.onFinish;
        if (onFinish != null) {
          try {
            onFinish(outcome);
          } on Object catch (error) {
            _log.warning('onFinish observer failed: ${error.runtimeType}');
          }
        }
        return (outcome: outcome, aborted: false);
      },
      preemptedIf: (r) => !r.aborted && endedByCaller(r.outcome),
      yieldsToPriority: aiOptions?.yieldsToPriority ?? false,
      cancel: cancel,
      maxWait: aiOptions?.maxWait,
    );
  } on QueueWaitExceeded {
    return OnlineFailed<T>(OnlineFailure(OnlineFailureKind.busy));
  }
  return switch (result) {
    QueueRan(value: (aborted: true, outcome: _)) => OnlineAbandoned<T>(),
    QueueRan(value: (:final outcome, aborted: false)) => finish(outcome),
    QueueCancelled() => OnlineAbandoned<T>(),
    QueuePreempted() => OnlineFailed<T>(OnlineFailure(OnlineFailureKind.busy)),
  };
}
