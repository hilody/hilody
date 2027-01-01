import '../net/plugin_fetch_rules.dart' show maxRetryAfter, minRetryAfter;
import 'plugin_engine.dart';
import 'run_outcome.dart';

/// Who stopped a job on purpose, if anyone; the first cause wins.
enum RunCancelCause { none, caller, pluginChanged, deadline }

/// [seconds] as a duration clamped to 1 s .. 15 min; null when not given.
Duration? clampRetryAfter(int? seconds) {
  if (seconds == null) return null;
  final wait = Duration(seconds: seconds);
  if (wait < minRetryAfter) return minRetryAfter;
  return wait > maxRetryAfter ? maxRetryAfter : wait;
}

/// The engine's answer as a [RunOutcome]. A sticky fetch failure never
/// changes the variant: it rides along. [rateLimitSeen] belongs to [RunOk]
/// only.
RunOutcome mapEngineResult(
  EngineResult result, {
  RunCancelCause cause = RunCancelCause.none,
  Duration? rateLimitSeen,
  bool tlsFailed = false,
  String pluginVersion = '',
  List<String> contactedHosts = const [],
  bool hostsMore = false,
}) {
  var failure = result.fetchFailure;
  // The runtime knows only `network` for a failed secure connection.
  if (tlsFailed && failure?.kind == FetchFailureKind.network) {
    failure = FetchFailureInfo(
      kind: FetchFailureKind.tls,
      message: failure!.message,
    );
  }
  return switch (result.status) {
    EngineStatus.ok => RunOk(
      result.outputJson,
      fetchFailure: failure,
      rateLimitSeen: rateLimitSeen,
      pluginVersion: pluginVersion,
      contactedHosts: contactedHosts,
      hostsMore: hostsMore,
    ),
    EngineStatus.scriptError => RunScriptError(
      _kindOf(result.errorKind),
      result.errorMessage,
      retryAfter: clampRetryAfter(result.retryAfterSec),
      fetchFailure: failure,
      pluginVersion: pluginVersion,
      contactedHosts: contactedHosts,
      hostsMore: hostsMore,
    ),
    EngineStatus.timeout => RunFailed(
      RunFailReason.timeout,
      fetchFailure: failure,
      contactedHosts: contactedHosts,
      hostsMore: hostsMore,
    ),
    EngineStatus.memory => RunFailed(
      RunFailReason.memory,
      fetchFailure: failure,
      contactedHosts: contactedHosts,
      hostsMore: hostsMore,
    ),
    EngineStatus.stack => RunFailed(
      RunFailReason.stack,
      fetchFailure: failure,
      contactedHosts: contactedHosts,
      hostsMore: hostsMore,
    ),
    EngineStatus.outputTooLarge => RunFailed(
      RunFailReason.outputTooLarge,
      fetchFailure: failure,
      contactedHosts: contactedHosts,
      hostsMore: hostsMore,
    ),
    EngineStatus.internal => RunFailed(
      RunFailReason.internal,
      fetchFailure: failure,
      contactedHosts: contactedHosts,
      hostsMore: hostsMore,
    ),
    EngineStatus.cancelled => switch (cause) {
      RunCancelCause.pluginChanged => RunCancelled(
        RunCancelReason.pluginChanged,
        contactedHosts: contactedHosts,
        hostsMore: hostsMore,
      ),
      RunCancelCause.deadline => RunFailed(
        RunFailReason.timeout,
        fetchFailure: failure,
        contactedHosts: contactedHosts,
        hostsMore: hostsMore,
      ),
      // No recorded cause (the runtime was reset): nobody to tell.
      RunCancelCause.caller || RunCancelCause.none => RunCancelled(
        RunCancelReason.caller,
        contactedHosts: contactedHosts,
        hostsMore: hostsMore,
      ),
    },
    EngineStatus.busy => const RunBusy(),
  };
}

RunErrorKind _kindOf(EngineErrorKind kind) => switch (kind) {
  EngineErrorKind.rateLimited => RunErrorKind.rateLimited,
  EngineErrorKind.server => RunErrorKind.server,
  EngineErrorKind.auth => RunErrorKind.auth,
  EngineErrorKind.quota => RunErrorKind.quota,
  EngineErrorKind.unavailable => RunErrorKind.unavailable,
  EngineErrorKind.network => RunErrorKind.network,
  EngineErrorKind.unsupported => RunErrorKind.unsupported,
  EngineErrorKind.restricted => RunErrorKind.restricted,
  EngineErrorKind.live => RunErrorKind.live,
  EngineErrorKind.invalidResponse ||
  EngineErrorKind.none => RunErrorKind.invalidResponse,
};
