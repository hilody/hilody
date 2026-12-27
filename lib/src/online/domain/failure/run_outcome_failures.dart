import '../../../plugins/domain/run/run_fault.dart';
import '../../../plugins/domain/run/run_outcome.dart';
import 'online_failure.dart';

/// What a run outcome means for an online call.
sealed class OnlineRunDecision {
  const OnlineRunDecision();
}

/// The script returned [json]. [sticky] is a failure seen inside the run that
/// only counts when the answer turns out empty.
final class OnlineRunData extends OnlineRunDecision {
  const OnlineRunData(this.json, this.sticky);

  final String json;
  final OnlineFailure? sticky;
}

final class OnlineRunFailed extends OnlineRunDecision {
  const OnlineRunFailed(this.failure);

  final OnlineFailure failure;
}

final class OnlineRunAbandoned extends OnlineRunDecision {
  const OnlineRunAbandoned();
}

OnlineRunFailed _fail(
  OnlineFailureKind kind, {
  Duration? retryAfter,
  DateTime? until,
  List<String> fieldTitles = const [],
}) => OnlineRunFailed(
  OnlineFailure(
    kind,
    retryAfter: retryAfter,
    until: until,
    fieldTitles: fieldTitles,
  ),
);

/// The online column of the shared fault: the failure and its parameters.
/// [role] tells a stream's `auth` from a page's.
OnlineFailure _fromFault(RunFault fault, OnlineScriptRole role) =>
    switch (fault.kind) {
      RunFaultKind.rateLimited || RunFaultKind.quota => OnlineFailure(
        OnlineFailureKind.rateLimited,
        retryAfter: fault.retryAfter,
      ),
      RunFaultKind.network => const OnlineFailure(OnlineFailureKind.network),
      RunFaultKind.timeout => const OnlineFailure(OnlineFailureKind.timeout),
      RunFaultKind.blockedHost => const OnlineFailure(
        OnlineFailureKind.blockedHost,
      ),
      RunFaultKind.server when fault.fetch?.kind == FetchFailureKind.tls =>
        const OnlineFailure(OnlineFailureKind.insecure),
      RunFaultKind.server ||
      RunFaultKind.notConsented ||
      RunFaultKind.invalidRequest => const OnlineFailure(
        OnlineFailureKind.server,
      ),
      // Wrong credentials on any script are the source's problem. A stream's
      // own kind lets the player tell it from a page's.
      RunFaultKind.auth => OnlineFailure(switch (role) {
        OnlineScriptRole.stream => OnlineFailureKind.authRequired,
        OnlineScriptRole.page => OnlineFailureKind.authFailed,
      }),
      RunFaultKind.gone => const OnlineFailure(OnlineFailureKind.gone),
      RunFaultKind.unsupported => const OnlineFailure(
        OnlineFailureKind.unsupported,
      ),
      RunFaultKind.invalidOutput => const OnlineFailure(
        OnlineFailureKind.invalidOutput,
      ),
      RunFaultKind.internal => const OnlineFailure(OnlineFailureKind.internal),
    };

/// The online column of the run contract, one row per outcome. No `default`:
/// a new outcome, error kind or reason breaks the build.
OnlineRunDecision decideOnlineRun(
  RunOutcome outcome, {
  required OnlineScriptRole role,
}) => switch (outcome) {
  RunOk(:final outputJson) => OnlineRunData(outputJson, switch (classifyFault(
    outcome,
  )) {
    null => null,
    final fault => _fromFault(fault, role),
  }),
  RunScriptError() ||
  RunFailed() => OnlineRunFailed(_fromFault(classifyFault(outcome)!, role)),
  RunCancelled(:final reason) => switch (reason) {
    RunCancelReason.caller => const OnlineRunAbandoned(),
    RunCancelReason.pluginChanged => _fail(OnlineFailureKind.pluginChanged),
  },
  RunBusy() => _fail(OnlineFailureKind.busy),
  RunPaused(:final until) => _fail(OnlineFailureKind.paused, until: until),
  RunNeedsConfig(:final fieldTitles) => _fail(
    OnlineFailureKind.needsConfig,
    fieldTitles: fieldTitles,
  ),
  RunUnavailable(:final reason) => switch (reason) {
    RunUnavailableReason.notInstalled => _fail(OnlineFailureKind.pluginMissing),
    RunUnavailableReason.packageUnreadable => _fail(OnlineFailureKind.internal),
    RunUnavailableReason.noScript => _fail(OnlineFailureKind.noScript),
  },
};
