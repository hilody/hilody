/// Why the last lookup of a track found nothing without anyone saying "no
/// lyrics".
enum LookupFailReason {
  /// Network, timeout, server or rate-limit failures; a retry is scheduled.
  network,

  /// Every asked source needs its configuration filled in.
  needsConfig,

  /// The sources answered badly or not at all (broken plugin, bad output).
  noAnswer,
}

/// The shortest wait before a recorded end is looked at again: an end whose
/// time is already over is kept this long instead of being dropped as it is
/// recorded (which would leave the track searching with nothing to wake it),
/// and a wake timer never waits less.
const minWake = Duration(seconds: 1);

/// How long a source still marked paused waits after its pause time has
/// passed (the pause notice is late: a clock change). Not [minWake]: asking
/// every second would repeat the lookup of the other sources for ever; the
/// notice that ends the pause resets sooner anyway.
const stalePauseRetry = Duration(seconds: 30);

/// How the lookup of one track ended without a result. Kept in memory only;
/// the lookup clears it when its retry time comes or the sources, the
/// settings or a plugin's configuration change.
sealed class LookupOutcome {
  const LookupOutcome({this.wakeAt});

  /// The earliest time any source still open for the track can be asked
  /// again (null: not before a reset). The end is live until then; the
  /// display times of the subclasses are for the text only.
  final DateTime? wakeAt;

  /// The same end with another [wakeAt].
  LookupOutcome withWakeAt(DateTime wakeAt) => switch (this) {
    LookupFailed(:final reason, :final asked, :final retryAt) => LookupFailed(
      reason: reason,
      asked: asked,
      retryAt: retryAt,
      wakeAt: wakeAt,
    ),
    LookupPaused(:final until) => LookupPaused(until, wakeAt: wakeAt),
    LookupNotFound() => LookupNotFound(wakeAt: wakeAt),
  };
}

/// Every source asked failed, or was skipped for needs-config, backoff or a
/// pause. [retryAt] is when the next try starts (null when nothing is
/// scheduled, e.g. every source needs configuration); [asked] is the number of
/// enabled sources it covered.
class LookupFailed extends LookupOutcome {
  const LookupFailed({
    required this.reason,
    required this.asked,
    this.retryAt,
    DateTime? wakeAt,
  }) : super(wakeAt: wakeAt ?? retryAt);

  final LookupFailReason reason;
  final int asked;
  final DateTime? retryAt;
}

/// The lookup ended with every open source answering "no match", or left
/// open only by a result it refused, or the plugins all missed while the
/// track's own source could not be asked. The track shows "not found". It
/// lives until [wakeAt] (the earliest retry of an open source); with a null
/// [wakeAt] it lives until the sources or settings change or the reject set
/// changes.
class LookupNotFound extends LookupOutcome {
  const LookupNotFound({super.wakeAt});
}

/// Every enabled source is paused (a rate-limit answer) until [until].
class LookupPaused extends LookupOutcome {
  const LookupPaused(this.until, {DateTime? wakeAt})
    : super(wakeAt: wakeAt ?? until);

  final DateTime until;
}
