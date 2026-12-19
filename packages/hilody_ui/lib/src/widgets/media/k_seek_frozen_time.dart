import 'package:material_ui/material_ui.dart';

/// Maximum allowed frozen animation timestamp, in seconds.
const double kSeekMaxFrozenTime = 10.0;

/// Maximum number of simulation steps performed during a frozen warm-up.
const int kSeekMaxWarmUpSteps = 400;

/// Validates a frozen animation timestamp in seconds.
///
/// Rejects non-finite, negative, or excessive durations (> [kSeekMaxFrozenTime])
/// at runtime so a caller cannot trigger unbounded warm-up loops during paint.
double validateSeekFrozenTime(double time) {
  if (!time.isFinite || time < 0 || time > kSeekMaxFrozenTime) {
    throw ArgumentError.value(
      time,
      'time',
      'Must be finite and in [0, $kSeekMaxFrozenTime]',
    );
  }
  return time;
}

/// Freezes seek bar animations (skin particles, sprite/Lottie thumbs, flat
/// effects, squiggle drift, and strands motion) at [time] seconds with full
/// energy and zero scheduled ticker frames.
///
/// Used by off-screen preview rendering; Now Playing never mounts this scope,
/// so normal playback behaviour is unchanged.
class KSeekFrozenTime extends InheritedWidget {
  KSeekFrozenTime({super.key, required this.time, required super.child}) {
    validateSeekFrozenTime(time);
  }

  /// Frozen animation timestamp, in seconds.
  final double time;

  /// Returns the enclosing frozen time in seconds, or null when live.
  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KSeekFrozenTime>()?.time;

  @override
  bool updateShouldNotify(KSeekFrozenTime oldWidget) => oldWidget.time != time;
}
