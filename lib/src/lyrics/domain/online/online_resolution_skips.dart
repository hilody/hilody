import '../lyrics_status.dart';
import 'lookup_outcome.dart';
import 'lyrics_source.dart';

/// The state of a lookup that has no source left to ask: every [open] source
/// is paused, in backoff or needs configuration (or is broken).
TrackLyrics stateWithoutRun(
  List<LyricsSource> open,
  int asked,
  Map<String, SourceBackoff> backoff,
  DateTime now,
) {
  final pausedEnds = [
    for (final s in open)
      if (s.problem == SourceProblem.paused && s.pausedUntil != null)
        s.pausedUntil!,
  ];
  if (pausedEnds.length == open.length) {
    return LyricsLookupPaused(_earliest(pausedEnds)!);
  }
  final counts = {for (final r in LookupFailReason.values) r: 0};
  final ends = <DateTime>[];
  for (final s in open) {
    final b = backoff[s.id];
    final LookupFailReason reason;
    switch (s.problem) {
      case SourceProblem.needsConfig:
        reason = LookupFailReason.needsConfig;
      case SourceProblem.broken:
        reason = LookupFailReason.noAnswer;
      case SourceProblem.paused:
        reason = LookupFailReason.network;
        if (s.pausedUntil != null) ends.add(s.pausedUntil!);
      case null:
        reason = b != null && !b.network
            ? LookupFailReason.noAnswer
            : LookupFailReason.network;
        if (b != null) ends.add(b.until);
    }
    counts[reason] = counts[reason]! + 1;
  }
  // The most frequent reason; a tie goes to the network (listed first).
  var reason = LookupFailReason.network;
  for (final r in LookupFailReason.values) {
    if (counts[r]! > counts[reason]!) reason = r;
  }
  return LyricsLookupFailed(
    reason: reason,
    asked: asked,
    retryAt: _earliest(ends),
  );
}

DateTime? _earliest(List<DateTime> times) {
  DateTime? best;
  for (final t in times) {
    if (best == null || t.isBefore(best)) best = t;
  }
  return best;
}

/// When [s] can be asked again: the end of its pause, or of its backoff; null
/// when only a change (a configuration, a repair) can bring it back.
DateTime? sourceWakeAt(LyricsSource s, SourceBackoff? backoff, DateTime now) =>
    switch (s.problem) {
      // A pause whose time has passed but is still marked: look again later,
      // not at once (see [stalePauseRetry]).
      SourceProblem.paused =>
        s.pausedUntil == null
            ? null
            : s.pausedUntil!.isAfter(now)
            ? s.pausedUntil
            : now.add(stalePauseRetry),
      SourceProblem.needsConfig || SourceProblem.broken => null,
      null => backoff?.until,
    };

/// The earliest retry time over [open] (null: not before a reset). An open
/// source that can be asked and has no running wait (its backoff ended while
/// the walk went on) can be asked now: [now]. The resolution never meets that
/// case (it asks such a source instead of ending), so there it only makes the
/// two callers agree.
DateTime? earliestWake(
  Iterable<LyricsSource> open,
  Map<String, SourceBackoff> backoff,
  DateTime now,
) {
  DateTime? best;
  for (final s in open) {
    final wait = backoff[s.id];
    final at = s.askable && (wait == null || !wait.until.isAfter(now))
        ? now
        : sourceWakeAt(s, wait, now);
    if (at != null && (best == null || at.isBefore(best))) best = at;
  }
  return best;
}

/// How the lookup ends when none of the [open] sources can be asked now. The
/// one end function of the resolution and of the job.
///
/// With a lyrics plugin eligible the end is the plugins' alone: every plugin
/// closed is "not found", else failed or paused from the open plugins (the
/// track's own source shows its trouble in its own row). With no plugin
/// eligible it comes from the own source. Either way the end lives until
/// [LookupOutcome.wakeAt], the earliest retry over every open source.
LookupOutcome endOutcome({
  required List<LyricsSource> eligible,
  required List<LyricsSource> open,
  required Map<String, SourceBackoff> backoff,
  required DateTime now,
}) {
  final wake = earliestWake(open, backoff, now);
  final plugins = eligible.where((s) => s.item == null).toList();
  if (plugins.isNotEmpty) {
    final pluginsOpen = open.where((s) => s.item == null).toList();
    if (pluginsOpen.isEmpty) return LookupNotFound(wakeAt: wake);
    return _outcomeOf(
      stateWithoutRun(pluginsOpen, plugins.length, backoff, now),
      wake,
    );
  }
  return _outcomeOf(stateWithoutRun(open, eligible.length, backoff, now), wake);
}

LookupOutcome _outcomeOf(TrackLyrics state, DateTime? wake) => switch (state) {
  LyricsLookupPaused(:final until) => LookupPaused(until, wakeAt: wake),
  LyricsLookupFailed(:final reason, :final asked, :final retryAt) =>
    LookupFailed(reason: reason, asked: asked, retryAt: retryAt, wakeAt: wake),
  _ => LookupNotFound(wakeAt: wake),
};

/// The state a recorded or computed end shows.
TrackLyrics stateOfOutcome(
  LookupOutcome outcome, {
  required int asked,
  required int off,
}) => switch (outcome) {
  LookupNotFound() => LyricsNotFound(asked: asked, off: off),
  LookupPaused(:final until) => LyricsLookupPaused(until),
  LookupFailed(:final reason, :final asked, :final retryAt) =>
    LyricsLookupFailed(reason: reason, asked: asked, retryAt: retryAt),
};
