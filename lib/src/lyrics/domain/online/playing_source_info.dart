import '../lyrics.dart';
import '../lyrics_status.dart';
import 'lyrics_source.dart';
import 'online_cache_pick.dart';
import 'online_rows.dart';
import 'playing_run.dart';

/// What the row "Nguồn đang phát" of the lyrics modal shows, first match wins.
enum PlayingRowState {
  /// A run of the source goes now.
  running,

  /// The source has lyrics for the track: its cache row has a result (also
  /// one the track refused), or the kept copy is the source's.
  found,

  /// The source answered "no lyrics" (a fresh miss).
  missed,

  /// The last run failed, or the source has a problem while its row is on.
  failed,

  /// The row's switch is off.
  off,

  /// Never asked.
  notAsked,
}

/// The failure of the last run, when it was seen on this very [source] (the
/// value with the row's switch). A changed source (switched, configured,
/// repaired, paused) no longer has it, whatever event did or did not come.
PlayingRunFailure? runFailureOf(LyricsSource source, PlayingRun? run) =>
    run?.failure != null && run!.failureOn == source ? run.failure : null;

/// Why the source cannot give lyrics now: the last run's failure, else the
/// standing problem of the source while its row is on. The one rule of the
/// row ("failed" + retry), of the tapped fetch (a retry counts as the
/// automatic result arriving late, unless an earlier tap that meant "use
/// these lyrics" failed: `PlayingRun.wanted`) and of `ownAskedBefore`
/// (through [runFailureOf]), so they cannot disagree.
PlayingRunFailure? playingFailure(LyricsSource source, PlayingRun? run) {
  final failure = runFailureOf(source, run);
  if (failure != null) return failure;
  if (!source.enabled) return null;
  return switch (source.problem) {
    SourceProblem.needsConfig => PlayingRunFailure.needsConfig,
    SourceProblem.broken => PlayingRunFailure.noAnswer,
    SourceProblem.paused => PlayingRunFailure.rateLimited,
    null => null,
  };
}

/// What the lyrics modal needs to draw the row of the track's own source.
class PlayingSourceInfo {
  const PlayingSourceInfo({
    required this.providerId,
    required this.name,
    required this.state,
    required this.selected,
    required this.kind,
    required this.instrumental,
    this.duration,
    this.failure,
  });

  final String providerId;
  final String name;
  final PlayingRowState state;

  /// The lyrics (or the instrumental result) the track shows are this
  /// source's.
  final bool selected;

  /// The copy a tap would give (the shown copy or the kept one first, else
  /// the cache row) is of this kind / instrumental.
  final LyricsKind kind;
  final bool instrumental;

  /// The track's duration.
  final Duration? duration;

  /// Set when [state] is [PlayingRowState.failed].
  final PlayingRunFailure? failure;

  @override
  bool operator ==(Object other) =>
      other is PlayingSourceInfo &&
      other.providerId == providerId &&
      other.name == name &&
      other.state == state &&
      other.selected == selected &&
      other.kind == kind &&
      other.instrumental == instrumental &&
      other.duration == duration &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(
    providerId,
    name,
    state,
    selected,
    kind,
    instrumental,
    duration,
    failure,
  );
}

/// The row of [source] (the track's own, with the row's switch applied).
/// [cache] are the rows of its item, [pin] the track's kept copy, [shown] what
/// the track shows now.
PlayingSourceInfo playingSourceInfo({
  required LyricsSource source,
  required PlayingRun? run,
  required List<OnlineCacheEntry> cache,
  required OnlinePick? pin,
  required TrackLyrics shown,
  required DateTime now,
  Duration? duration,
}) {
  final id = source.id;
  final rows = [
    for (final e in cache)
      if (e.providerId == id) e,
  ];
  final row = rows.isEmpty ? null : rows.first;
  final pinOwn = pin != null && pin.usable && pin.providerId == id ? pin : null;
  final selected = switch (shown) {
    LyricsShown(:final lyrics) => lyrics.online?.providerId == id,
    LyricsInstrumental(:final ref) => ref.providerId == id,
    _ => false,
  };
  final hasResult = row != null && row.hasResult;
  final failure = playingFailure(source, run);
  final state = run?.running ?? false
      ? PlayingRowState.running
      : hasResult || pinOwn != null
      ? PlayingRowState.found
      : row != null && isCacheMiss(row, now)
      ? PlayingRowState.missed
      : failure != null
      ? PlayingRowState.failed
      : !source.enabled
      ? PlayingRowState.off
      : PlayingRowState.notAsked;
  // The copy a tap would give.
  LyricsKind? kind;
  final bool instrumental;
  if (selected) {
    kind = shown is LyricsShown ? shown.lyrics.kind : null;
    instrumental = shown is LyricsInstrumental;
  } else if (pinOwn != null) {
    kind = pinOwn.text?.kind;
    instrumental = pinOwn.text == null && pinOwn.instrumental;
  } else {
    kind = hasResult ? row.text?.kind : null;
    instrumental = hasResult && row.text == null && row.instrumental;
  }
  return PlayingSourceInfo(
    providerId: id,
    name: source.name,
    state: state,
    selected: selected,
    kind: kind ?? LyricsKind.plain,
    instrumental: instrumental,
    duration: duration,
    failure: state == PlayingRowState.failed ? failure : null,
  );
}
