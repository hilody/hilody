import '../../domain/online/lyrics_match.dart';

/// Which way a result's length differs from the song's.
enum ResultDeltaKind { equal, longer, shorter }

/// The signed difference of a result's length against the song's, always
/// shown. Within [maxDurationDelta] it is the difference rounded to the
/// nearest second (so 0.4 s is equal) in a plain colour; beyond it the whole
/// seconds rounded up, so a 3.4 s gap never reads as "+3 s", marked as a
/// warning ([beyond]).
class ResultDelta {
  const ResultDelta(this.kind, this.seconds, {this.beyond = false});

  final ResultDeltaKind kind;

  /// Zero for [ResultDeltaKind.equal].
  final int seconds;

  /// More than [maxDurationDelta] apart: possibly another version.
  final bool beyond;

  @override
  bool operator ==(Object other) =>
      other is ResultDelta &&
      other.kind == kind &&
      other.seconds == seconds &&
      other.beyond == beyond;

  @override
  int get hashCode => Object.hash(kind, seconds, beyond);
}

/// The [ResultDelta] of [result] against [song]; null when either length is
/// unknown (the row then shows no difference).
ResultDelta? resultDelta(Duration? result, Duration? song) {
  if (result == null || song == null) return null;
  final diff = result - song;
  final beyond = diff.abs() > maxDurationDelta;
  final micros = diff.abs().inMicroseconds;
  final seconds = beyond
      ? (micros / Duration.microsecondsPerSecond).ceil()
      : (micros / Duration.microsecondsPerSecond).round();
  if (seconds == 0) return const ResultDelta(ResultDeltaKind.equal, 0);
  return ResultDelta(
    diff.isNegative ? ResultDeltaKind.shorter : ResultDeltaKind.longer,
    seconds,
    beyond: beyond,
  );
}
