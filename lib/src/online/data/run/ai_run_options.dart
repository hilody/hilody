import '../../../plugins/data/run/plugin_runner.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import '../../../plugins/domain/run/run_request.dart';
import '../../domain/failure/online_failure.dart';
import 'install_run_queue.dart';
import 'run_finish.dart';

/// Optional per-call controls for AI source runs on `StreamingRunClient` and
/// `OnlineBrowseClient`. Passing `null` keeps the default Online-tab behaviour.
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

  /// Awaited at the queue turn after the lock check and right before
  /// `PluginRunner.run`. Returning `false` or throwing aborts the call as
  /// `OnlineAbandoned` without dispatching the runner or retrying.
  final Future<bool> Function(PluginRunRequest request)? onStart;

  /// Called with the raw [RunOutcome] right after `PluginRunner.run` returns.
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

/// Runs [request] on [queue] with optional fail-closed [lockedIds] check at
/// the turn and optional [aiOptions]. Handles `QueueWaitExceeded` as `busy`
/// and `onStart` refusal/throw as `OnlineAbandoned`.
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
          final bool allowed;
          try {
            allowed = await onStart(request);
          } on Object {
            return (
              outcome: const RunCancelled(RunCancelReason.caller),
              aborted: true,
            );
          }
          if (!allowed) {
            return (
              outcome: const RunCancelled(RunCancelReason.caller),
              aborted: true,
            );
          }
          if (turn.isCancelled) {
            return (
              outcome: const RunCancelled(RunCancelReason.caller),
              aborted: false,
            );
          }
        }
        final outcome = await runner.run(request, cancel: turn);
        aiOptions?.onFinish?.call(outcome);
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
