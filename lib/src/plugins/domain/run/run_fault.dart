import 'run_outcome.dart';

/// What a failed plugin run means, in one vocabulary for every feature that
/// runs plugins. Each feature maps it to its own error type; skip and cancel
/// outcomes are not faults.
enum RunFaultKind {
  /// The service asked to wait ([RunFault.retryAfter]).
  rateLimited,

  /// The service's quota is used up ([RunFault.retryAfter]).
  quota,

  /// The device's connection failed (a socket failure).
  network,

  /// The host stopped the run at its deadline.
  timeout,

  /// The service or the plugin failed.
  server,

  /// The host the plugin asked for is not allowed.
  blockedHost,

  /// The user has not agreed to a host the plugin asked for.
  notConsented,

  /// The plugin's own request was refused before it was sent.
  invalidRequest,

  /// The credentials were refused.
  auth,

  /// The item is gone (removed, or it does not exist).
  gone,

  /// The plugin cannot serve this content.
  unsupported,

  /// The item is there, but this user may not have it (paid, age, region).
  restricted,

  /// The item is a live broadcast.
  live,

  /// The answer or the run broke a limit (bad output, memory, stack, size).
  invalidOutput,

  /// The runtime or the app failed.
  internal,
}

/// A failure of a plugin run. It carries no free text of the plugin: what a
/// script wrote may echo the conversation or the settings, so a feature that
/// needs it reads it from the outcome it switches on.
class RunFault {
  const RunFault(this.kind, {this.retryAfter, this.fetch});

  final RunFaultKind kind;

  /// The wait the service or the script asked for.
  final Duration? retryAfter;

  /// The first failing host `fetch` of the run, when there was one.
  final FetchFailureInfo? fetch;

  /// The host's secure connection was refused.
  bool get insecure => fetch?.kind == FetchFailureKind.tls;
}

/// The fault a failed host `fetch` stands for on its own.
///
/// An `abandoned` fetch is a run the host stopped, and only its deadline
/// reaches a result, so it is a [RunFaultKind.timeout], never a network
/// failure.
RunFault fetchFault(FetchFailureInfo fetch) => switch (fetch.kind) {
  FetchFailureKind.network => RunFault(RunFaultKind.network, fetch: fetch),
  // Not the device's connection: the host's side of it failed.
  FetchFailureKind.tls => RunFault(RunFaultKind.server, fetch: fetch),
  FetchFailureKind.abandoned => RunFault(RunFaultKind.timeout, fetch: fetch),
  FetchFailureKind.rateLimited => RunFault(
    RunFaultKind.rateLimited,
    retryAfter: fetch.retryAfter,
    fetch: fetch,
  ),
  FetchFailureKind.blockedHost => RunFault(
    RunFaultKind.blockedHost,
    fetch: fetch,
  ),
  FetchFailureKind.notConsented => RunFault(
    RunFaultKind.notConsented,
    fetch: fetch,
  ),
  FetchFailureKind.invalidRequest => RunFault(
    RunFaultKind.invalidRequest,
    fetch: fetch,
  ),
  FetchFailureKind.invalidResponse => RunFault(
    RunFaultKind.invalidOutput,
    fetch: fetch,
  ),
};

/// The fault [outcome] stands for, or null when it is not one: a clean
/// [RunOk] (a feature decides whether a failure kept inside a run counts),
/// a cancel, a skip.
///
/// - [RunOk]: a rate limit seen, else its failing fetch.
/// - [RunScriptError]: the script's own kind decides; a rate limit, quota,
///   auth, unavailable, unsupported, restricted or live error is never
///   overridden by a fetch.
///   A network, server or invalid-response error with a socket failure
///   behind it is [RunFaultKind.network], with a blocked host
///   [RunFaultKind.blockedHost]; without them a script that says "network"
///   is a [RunFaultKind.server] fault (its socket did not fail).
/// - [RunFailed]: a timeout is [RunFaultKind.network] when a socket failure
///   was in flight, else [RunFaultKind.timeout]; with [fetchWinsOnFailed] a
///   fetch behind the failure decides, whatever the reason.
RunFault? classifyFault(RunOutcome outcome, {bool fetchWinsOnFailed = false}) =>
    switch (outcome) {
      RunOk(:final rateLimitSeen, :final fetchFailure) =>
        rateLimitSeen != null
            ? RunFault(
                RunFaultKind.rateLimited,
                retryAfter: rateLimitSeen,
                fetch: fetchFailure,
              )
            : fetchFailure == null
            ? null
            : fetchFault(fetchFailure),
      RunScriptError() => _scriptFault(outcome),
      RunFailed(:final reason, :final fetchFailure) =>
        fetchWinsOnFailed && fetchFailure != null
            ? fetchFault(fetchFailure)
            : _failedFault(reason, fetchFailure),
      RunCancelled() ||
      RunBusy() ||
      RunPaused() ||
      RunNeedsConfig() ||
      RunUnavailable() => null,
    };

RunFault _scriptFault(RunScriptError e) {
  final fetch = e.fetchFailure;
  RunFault fault(RunFaultKind kind) =>
      RunFault(kind, retryAfter: e.retryAfter, fetch: fetch);
  // A socket failure inside the run is the device's connection; a refused
  // host is the host's. Anything else leaves the script's own kind.
  RunFault viaFetch(RunFaultKind own) => switch (fetch?.kind) {
    FetchFailureKind.network => fault(RunFaultKind.network),
    FetchFailureKind.blockedHost => fault(RunFaultKind.blockedHost),
    FetchFailureKind.tls => fault(RunFaultKind.server),
    FetchFailureKind.notConsented ||
    FetchFailureKind.abandoned ||
    FetchFailureKind.invalidRequest ||
    FetchFailureKind.invalidResponse ||
    FetchFailureKind.rateLimited ||
    null => fault(own),
  };
  return switch (e.kind) {
    RunErrorKind.rateLimited => fault(RunFaultKind.rateLimited),
    RunErrorKind.quota => fault(RunFaultKind.quota),
    RunErrorKind.network ||
    RunErrorKind.server => viaFetch(RunFaultKind.server),
    RunErrorKind.invalidResponse => viaFetch(RunFaultKind.invalidOutput),
    RunErrorKind.auth => fault(RunFaultKind.auth),
    RunErrorKind.unavailable => fault(RunFaultKind.gone),
    RunErrorKind.unsupported => fault(RunFaultKind.unsupported),
    RunErrorKind.restricted => fault(RunFaultKind.restricted),
    RunErrorKind.live => fault(RunFaultKind.server),
  };
}

RunFault _failedFault(RunFailReason reason, FetchFailureInfo? fetch) {
  RunFault fault(RunFaultKind kind) => RunFault(kind, fetch: fetch);
  return switch (reason) {
    RunFailReason.timeout =>
      fetch?.kind == FetchFailureKind.network
          ? fault(RunFaultKind.network)
          : fault(RunFaultKind.timeout),
    RunFailReason.memory ||
    RunFailReason.stack ||
    RunFailReason.outputTooLarge => fault(RunFaultKind.invalidOutput),
    RunFailReason.internal => fault(RunFaultKind.internal),
  };
}
