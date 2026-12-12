import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

/// Radius in dp on each side of the playhead over which strands smoothly
/// converge to the centre line when `thumb == dot` or `look.pinch == true`.
const double strandsPinchRadius = 24;

/// Visual amplitude floor when paused (strands settle gently to 72 % over
/// `seekEnergyFade` instead of collapsing to a flat line, while `SeekClock`
/// still stops at energy 0 so 0 frames run while paused).
const double strandsPausedAmplitudeFloor = 0.72;

class StrandSpec {
  const StrandSpec({
    required this.freq,
    required this.speed,
    required this.phase,
    required this.width,
    required this.alpha,
    required this.ampScale,
  });

  final double freq;
  final double speed;
  final double phase;
  final double width;
  final double alpha;
  final double ampScale;
}

const List<StrandSpec> strandSpecs = [
  StrandSpec(
    freq: 3.1,
    speed: 1.05,
    phase: 0.0,
    width: 2.2,
    alpha: 0.96,
    ampScale: 1.00,
  ),
  StrandSpec(
    freq: 4.6,
    speed: 1.45,
    phase: 1.7,
    width: 1.6,
    alpha: 0.74,
    ampScale: 0.88,
  ),
  StrandSpec(
    freq: 6.4,
    speed: 1.95,
    phase: 3.4,
    width: 1.25,
    alpha: 0.54,
    ampScale: 0.76,
  ),
  StrandSpec(
    freq: 8.5,
    speed: 2.55,
    phase: 5.1,
    width: 0.95,
    alpha: 0.40,
    ampScale: 0.64,
  ),
];

/// Smooth decorative envelope (0..1) used when `motion == drift` or while no
/// waveform levels are available.
double strandsProceduralEnvelope(double t) {
  final swell =
      0.54 +
      0.24 * math.sin(t * math.pi * 5.2 + 0.4) +
      0.14 * math.cos(t * math.pi * 11.4 + 1.2);
  final edge = math.min(1.0, math.min(t * 14.0, (1.0 - t) * 14.0));
  return swell.clamp(0.0, 1.0) * (0.28 + 0.72 * edge);
}

/// C1 smoothstep pinch factor (0 at [playX], 1 at >= [strandsPinchRadius] away).
double strandsPinchFactor(double x, double playX) {
  final dist = (x - playX).abs();
  if (dist >= strandsPinchRadius) return 1.0;
  final u = dist / strandsPinchRadius;
  return u * u * (3.0 - 2.0 * u);
}

/// Resamples contrast-stretched [levels] (0..255 over [levelsDurationUs]) onto
/// `steps + 1` points covering [durationUs] by window-averaging all bins in
/// each step window, followed by a radius-2 moving average. Positions past
/// [levelsDurationUs] return 0. Returns an empty list when [steps] <= 0.
Float32List strandsResampleEnvelope({
  required Uint8List levels,
  required int steps,
  required int durationUs,
  required int levelsDurationUs,
}) {
  if (steps <= 0) return Float32List(0);
  final count = steps + 1;
  final raw = Float32List(count);
  final n = levels.length;
  if (n == 0 || durationUs <= 0 || levelsDurationUs <= 0) return raw;

  final stepUs = durationUs / steps;
  for (var i = 0; i < count; i++) {
    final centerUs = i * stepUs;
    final startUs = math.max(0.0, centerUs - stepUs * 0.5);
    final endUs = math.min(durationUs.toDouble(), centerUs + stepUs * 0.5);
    if (startUs >= levelsDurationUs) {
      raw[i] = 0;
      continue;
    }
    final first = (startUs / levelsDurationUs * n).floor().clamp(0, n - 1);
    final last = (endUs / levelsDurationUs * n).ceil().clamp(first + 1, n);
    var sum = 0;
    for (var b = first; b < last; b++) {
      sum += levels[b];
    }
    raw[i] = sum / (last - first) / 255.0;
  }

  final smoothed = Float32List(count);
  for (var i = 0; i < count; i++) {
    var sum = 0.0;
    var cnt = 0;
    for (var k = -2; k <= 2; k++) {
      final j = i + k;
      if (j >= 0 && j < count) {
        sum += raw[j];
        cnt++;
      }
    }
    smoothed[i] = sum / cnt;
  }
  return smoothed;
}

/// Live strand pulse multiplier while playing in `music` mode (scaled by
/// [energy] 0..1 so pausing eases out smoothly instead of snapping in 1 frame).
double strandsMusicPulse(double headLevel, double time, {double energy = 1}) {
  final raw = 0.94 + 0.12 * headLevel * (0.5 + 0.5 * math.sin(time * 6.0));
  return 1.0 + (raw - 1.0) * energy;
}

/// Live dot beat factor (0..1) while playing in `music` mode (scaled by
/// [energy] 0..1 so pausing eases out smoothly).
double strandsDotBeat(double headLevel, double time, {double energy = 1}) =>
    headLevel * (0.72 + 0.28 * math.sin(time * 7.5)) * energy;

/// Reusable paints, paths, gradient, and resampled RMS envelope owned by
/// `KStrandsTrack`'s state so `StrandsPainter.paint` allocates nothing per frame.
class StrandsPaintCache {
  final List<Path> paths = List<Path>.generate(4, (_) => Path());
  final Paint stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final Paint fill = Paint()..style = PaintingStyle.fill;

  ui.Shader? _gradient;
  double _gradWidth = -1;
  Color? _gradA;
  Color? _gradB;

  Uint8List? _rawLevels;
  int _envSteps = -1;
  int _envDurationUs = -1;
  int _envLevelsDurationUs = -1;
  Float32List? _envelope;

  ui.Shader gradient(double width, Color a, Color b) {
    if (_gradient == null ||
        _gradWidth != width ||
        _gradA != a ||
        _gradB != b) {
      _gradWidth = width;
      _gradA = a;
      _gradB = b;
      _gradient = ui.Gradient.linear(Offset.zero, Offset(width, 0), [a, b]);
    }
    return _gradient!;
  }

  Float32List? envelope(
    Uint8List? levels, {
    required int steps,
    required int durationUs,
    required int levelsDurationUs,
  }) {
    if (levels == null ||
        levels.isEmpty ||
        steps <= 0 ||
        durationUs <= 0 ||
        levelsDurationUs <= 0) {
      _rawLevels = null;
      _envelope = null;
      return null;
    }
    if (!identical(levels, _rawLevels) ||
        steps != _envSteps ||
        durationUs != _envDurationUs ||
        levelsDurationUs != _envLevelsDurationUs) {
      _rawLevels = levels;
      _envSteps = steps;
      _envDurationUs = durationUs;
      _envLevelsDurationUs = levelsDurationUs;
      _envelope = strandsResampleEnvelope(
        levels: levels,
        steps: steps,
        durationUs: durationUs,
        levelsDurationUs: levelsDurationUs,
      );
    }
    return _envelope;
  }
}
