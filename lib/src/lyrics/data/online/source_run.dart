import '../../../plugins/domain/run/run_fault.dart';
import '../../../plugins/domain/run/run_outcome.dart';

/// Why one source's run did not give lyrics data, in the lyrics module's
/// terms (the run contract's lyrics column).
enum SourceFailKind {
  /// Network, timeout.
  network,

  /// The service or the plugin failed (server, auth, internal).
  server,

  /// A rate limit or a quota; the source is paused or in backoff.
  rateLimited,

  /// The plugin answered badly (bad output, memory, stack, too large).
  invalid,
}

/// Why a source was left alone without a failure.
enum SourceSkip { busy, pluginChanged, unavailable, needsConfig, paused }

/// The result of one run of a source as the lookup and the search see it.
sealed class SourceRun<T> {
  const SourceRun();
}

/// Data the plugin returned and the reader accepted.
final class SourceOk<T> extends SourceRun<T> {
  const SourceOk(this.value, {this.partial = false});

  final T value;

  /// A request inside the run failed, so [value] may lack what that request
  /// would have added.
  final bool partial;
}

/// A failure; [retryAfter] is the service's own wait request.
final class SourceFailed<T> extends SourceRun<T> {
  const SourceFailed(this.kind, {this.retryAfter, this.quota = false});

  final SourceFailKind kind;
  final Duration? retryAfter;

  /// A [SourceFailKind.rateLimited] that is a used-up quota: no wait brings it
  /// back at a known time.
  final bool quota;
}

/// Nothing was asked of the service.
final class SourceSkipped<T> extends SourceRun<T> {
  const SourceSkipped(this.reason, {this.until});

  final SourceSkip reason;

  /// End of the pause for [SourceSkip.paused].
  final DateTime? until;
}

/// The caller cancelled the run: nothing to record.
final class SourceAbandoned<T> extends SourceRun<T> {
  const SourceAbandoned();
}

/// The run outcome reduced to what a lyrics caller decides on.
sealed class RunDecision {
  const RunDecision();
}

/// The script returned [json]; [sticky] is a failure that happened inside the
/// run (a failed `fetch` the script caught, or a 429 / 503 it saw). It never
/// replaces non-empty data.
final class DecisionData extends RunDecision {
  const DecisionData(this.json, this.sticky);

  final String json;
  final SourceFailed<Never>? sticky;
}

final class DecisionFailed extends RunDecision {
  const DecisionFailed(this.failure);

  final SourceFailed<Never> failure;
}

final class DecisionSkipped extends RunDecision {
  const DecisionSkipped(this.reason, {this.until});

  final SourceSkip reason;
  final DateTime? until;
}

final class DecisionAbandoned extends RunDecision {
  const DecisionAbandoned();
}

SourceFailed<Never> _failed(SourceFailKind kind, [Duration? retryAfter]) =>
    SourceFailed<Never>(kind, retryAfter: retryAfter);

/// The lyrics column of the shared fault. This module has no states for a
/// blocked host, a bad key, a gone, restricted or live item or unsupported
/// content: they are shown like a server failure.
SourceFailed<Never> _fromFault(RunFault fault) => switch (fault.kind) {
  RunFaultKind.rateLimited => _failed(
    SourceFailKind.rateLimited,
    fault.retryAfter,
  ),
  RunFaultKind.quota => SourceFailed<Never>(
    SourceFailKind.rateLimited,
    retryAfter: fault.retryAfter,
    quota: true,
  ),
  // A timeout is the same retryable state as a failed socket.
  RunFaultKind.network ||
  RunFaultKind.timeout => _failed(SourceFailKind.network),
  RunFaultKind.server ||
  RunFaultKind.blockedHost ||
  RunFaultKind.notConsented ||
  RunFaultKind.invalidRequest ||
  RunFaultKind.auth ||
  RunFaultKind.gone ||
  RunFaultKind.unsupported ||
  RunFaultKind.restricted ||
  RunFaultKind.live ||
  RunFaultKind.internal => _failed(SourceFailKind.server),
  RunFaultKind.invalidOutput => _failed(SourceFailKind.invalid),
};

/// The lyrics column of the run contract, one row per outcome. No `default`:
/// a new outcome breaks the build.
RunDecision decideRun(RunOutcome outcome) => switch (outcome) {
  // A failure inside the run (a caught fetch error, a 429) is kept for the
  // caller to use only when the answer is empty.
  RunOk(:final outputJson) => DecisionData(outputJson, switch (classifyFault(
    outcome,
  )) {
    null => null,
    final fault => _fromFault(fault),
  }),
  RunScriptError() ||
  RunFailed() => DecisionFailed(_fromFault(classifyFault(outcome)!)),
  RunCancelled(:final reason) => switch (reason) {
    RunCancelReason.caller => const DecisionAbandoned(),
    RunCancelReason.pluginChanged => const DecisionSkipped(
      SourceSkip.pluginChanged,
    ),
  },
  RunBusy() => const DecisionSkipped(SourceSkip.busy),
  RunPaused(:final until) => DecisionSkipped(SourceSkip.paused, until: until),
  RunNeedsConfig() => const DecisionSkipped(SourceSkip.needsConfig),
  RunUnavailable() => const DecisionSkipped(SourceSkip.unavailable),
};
