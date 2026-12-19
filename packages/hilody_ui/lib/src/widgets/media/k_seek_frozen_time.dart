import 'package:material_ui/material_ui.dart';

/// Freezes seek bar animations (skin particles, sprite/Lottie thumbs, flat
/// effects, squiggle drift, and strands motion) at [time] seconds with full
/// energy and zero scheduled ticker frames.
///
/// Used by off-screen preview rendering; Now Playing never mounts this scope,
/// so normal playback behaviour is unchanged.
class KSeekFrozenTime extends InheritedWidget {
  const KSeekFrozenTime({super.key, required this.time, required super.child})
    : assert(time >= 0);

  /// Frozen animation timestamp, in seconds.
  final double time;

  /// Returns the enclosing frozen time in seconds, or null when live.
  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KSeekFrozenTime>()?.time;

  @override
  bool updateShouldNotify(KSeekFrozenTime oldWidget) => oldWidget.time != time;
}
