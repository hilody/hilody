/// How far the length of a found result (lyrics, song info) is from the song's.
library;

/// Largest gap, inclusive, of a result that fits the song; beyond it the result
/// is possibly another version. The automatic lyrics match uses it too.
const maxDurationDelta = Duration(seconds: 3);

/// Which way a result's length differs from the song's.
enum DurationDeltaKind { equal, longer, shorter }

/// The signed difference of a result's length against the song's, always
/// shown. Within [maxDurationDelta] it is the difference rounded to the
/// nearest second (so 0.4 s is equal) in a plain colour; beyond it the whole
/// seconds rounded up, so a 3.4 s gap never reads as "+3 s", marked as a
/// warning ([beyond]).
class DurationDelta {
  const DurationDelta(this.kind, this.seconds, {this.beyond = false});

  final DurationDeltaKind kind;

  /// Zero for [DurationDeltaKind.equal].
  final int seconds;

  /// More than [maxDurationDelta] apart: possibly another version.
  final bool beyond;

  @override
  bool operator ==(Object other) =>
      other is DurationDelta &&
      other.kind == kind &&
      other.seconds == seconds &&
      other.beyond == beyond;

  @override
  int get hashCode => Object.hash(kind, seconds, beyond);
}

/// The [DurationDelta] of [result] against [song]; null when either length is
/// unknown (the row then shows no difference).
DurationDelta? durationDelta(Duration? result, Duration? song) {
  if (result == null || song == null) return null;
  final diff = result - song;
  final beyond = diff.abs() > maxDurationDelta;
  final micros = diff.abs().inMicroseconds;
  final seconds = beyond
      ? (micros / Duration.microsecondsPerSecond).ceil()
      : (micros / Duration.microsecondsPerSecond).round();
  if (seconds == 0) return const DurationDelta(DurationDeltaKind.equal, 0);
  return DurationDelta(
    diff.isNegative ? DurationDeltaKind.shorter : DurationDeltaKind.longer,
    seconds,
    beyond: beyond,
  );
}
