/// Why the last run of the track's own source gave no answer.
enum PlayingRunFailure { network, needsConfig, rateLimited, noAnswer }

/// What is known of the runs of one own-source item: whether one goes now,
/// and how the last one failed (kept while the next goes, it says "was asked
/// before").
class PlayingRun {
  const PlayingRun({this.running = false, this.failure});

  final bool running;
  final PlayingRunFailure? failure;

  bool get isEmpty => !running && failure == null;

  @override
  bool operator ==(Object other) =>
      other is PlayingRun &&
      other.running == running &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(running, failure);

  @override
  String toString() => 'PlayingRun($running, $failure)';
}
