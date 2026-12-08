import 'lyrics_source.dart';

/// Why the last run of the track's own source gave no answer.
enum PlayingRunFailure { network, needsConfig, rateLimited, noAnswer }

/// How a run of the own source ended, for a walk that waited for it.
enum PlayingRunEnd {
  /// The source answered (lyrics or none): a row was written.
  answered,

  /// The run failed or was skipped.
  failed,

  /// The run was left without an answer (cancelled, released, disposed).
  abandoned,
}

/// What is known of the runs of one own-source item: whether one goes now,
/// and how the last one failed (kept while the next goes, it says "was asked
/// before"). A failure belongs to the source value it was seen on
/// ([failureOn], with the row's switch): a changed source (switched, fixed,
/// configured, paused) no longer has it.
///
/// [wanted] is the retry intent: a tap that meant "use these lyrics" failed
/// and the source has not answered since. It outlives every later run that
/// does not answer (automatic ones too) and a change of the source value, so
/// the retry that follows still keeps the lyrics for the track.
class PlayingRun {
  const PlayingRun({
    this.running = false,
    this.failure,
    this.failureOn,
    this.wanted = false,
  });

  final bool running;
  final PlayingRunFailure? failure;
  final LyricsSource? failureOn;
  final bool wanted;

  bool get isEmpty => !running && failure == null && !wanted;

  @override
  bool operator ==(Object other) =>
      other is PlayingRun &&
      other.running == running &&
      other.failure == failure &&
      other.failureOn == failureOn &&
      other.wanted == wanted;

  @override
  int get hashCode => Object.hash(running, failure, failureOn, wanted);

  @override
  String toString() => 'PlayingRun($running, $failure, wanted: $wanted)';
}
