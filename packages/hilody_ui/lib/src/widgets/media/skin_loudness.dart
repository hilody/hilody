import 'dart:math' as math;
import 'dart:typed_data';

import 'k_seek_skin.dart';
import 'squiggle_painter.dart' show squiggleLevelAt;
import 'waveform_bars.dart' show waveformContrastLevels;

/// The stretched levels of each set of raw ones, so a set is stretched once.
final _stretched = Expando<Uint8List>();

/// Loudness 0..1 at [progress] (the finger while it drags) for [style], from
/// the raw [levels] over [levelsDuration] ([duration] when null). Null when
/// the skin does not follow the music or there is no waveform.
double? skinLoudnessAt(
  KSeekSkinStyle? style,
  Uint8List? levels, {
  required double progress,
  required Duration? duration,
  Duration? levelsDuration,
}) {
  if (style == null || !style.skin.followsMusic) return null;
  if (levels == null || duration == null) return null;
  return squiggleLevelAt(
    _stretched[levels] ??= waveformContrastLevels(levels),
    position: duration * progress.clamp(0.0, 1.0),
    length: levelsDuration ?? duration,
  );
}

/// Time constants of [SkinLoudness], in seconds.
const double _rise = 0.1;
const double _fall = 0.4;

/// The loudness as a skin moves with it: up fast, down slowly, on the clock of
/// its layer. [weight] is how much of it applies: it eases in when a waveform
/// arrives late and out when it goes, so nothing jumps.
class SkinLoudness {
  double level = 0;
  double weight = 0;
  double _time = 0;
  bool _started = false;

  /// Moves to [target] (null: no waveform) at [time] of the clock. The first
  /// call, and every call with [snap] (a frozen picture), goes there at once.
  void advance(double time, double? target, {bool snap = false}) {
    final dt = math.max(0.0, time - _time);
    _time = time;
    final wanted = target == null ? 0.0 : 1.0;
    if (snap || !_started) {
      _started = true;
      level = target ?? 0;
      weight = wanted;
      return;
    }
    if (target != null) {
      level = weight < 0.01 ? target : _ease(level, target, dt);
    }
    weight = _ease(weight, wanted, dt);
  }

  static double _ease(double from, double to, double dt) =>
      from + (to - from) * (1 - math.exp(-dt / (to > from ? _rise : _fall)));
}
