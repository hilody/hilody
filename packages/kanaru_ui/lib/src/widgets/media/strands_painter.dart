import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'seek_clock.dart';
import 'seek_glow.dart';
import 'seek_look.dart';

/// Radius in dp on each side of the playhead over which strands smoothly
/// converge to the centre line when `thumb == dot` or `look.pinch == true`.
const double strandsPinchRadius = 24;

/// Opacity multiplier of the unplayed right half.
const double _restAlpha = 0.26;

/// Visual amplitude floor when paused (strands settle gently to 72 % over
/// [seekEnergyFade] instead of collapsing to a flat line, while [SeekClock]
/// still stops at energy 0 so 0 frames run while paused).
const double strandsPausedAmplitudeFloor = 0.72;

class _StrandSpec {
  const _StrandSpec({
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

const List<_StrandSpec> _strandSpecs = [
  _StrandSpec(
    freq: 3.1,
    speed: 1.05,
    phase: 0.0,
    width: 2.2,
    alpha: 0.96,
    ampScale: 1.00,
  ),
  _StrandSpec(
    freq: 4.6,
    speed: 1.45,
    phase: 1.7,
    width: 1.6,
    alpha: 0.74,
    ampScale: 0.88,
  ),
  _StrandSpec(
    freq: 6.4,
    speed: 1.95,
    phase: 3.4,
    width: 1.25,
    alpha: 0.54,
    ampScale: 0.76,
  ),
  _StrandSpec(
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
/// [levelsDurationUs] return 0.
Float32List strandsResampleEnvelope({
  required Uint8List levels,
  required int steps,
  required int durationUs,
  required int levelsDurationUs,
}) {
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

/// Live strand pulse multiplier while playing in `music` mode.
double strandsMusicPulse(double headLevel, double time) =>
    0.94 + 0.12 * headLevel * (0.5 + 0.5 * math.sin(time * 6.0));

/// Live dot beat factor (0..1) while playing in `music` mode.
double strandsDotBeat(double headLevel, double time) =>
    headLevel * (0.72 + 0.28 * math.sin(time * 7.5));

/// Reusable paints, paths, gradient, and resampled RMS envelope owned by
/// `KStrandsTrack`'s state so [StrandsPainter.paint] allocates nothing per frame.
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
        durationUs <= 0 ||
        levelsDurationUs <= 0) {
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

/// Paints 2–4 interwoven sine wave strands clipped at [progress], with
/// optional RMS music envelope, smoothstep pinch for dot/custom thumbs, and
/// Strands-specific bar/dot thumbs.
class StrandsPainter extends CustomPainter {
  StrandsPainter({
    required this.progress,
    required this.look,
    required this.primary,
    Color? secondary,
    required this.surface,
    required this.cache,
    required this.clock,
    required this.showThumb,
    required this.playing,
    required this.reduceMotion,
    this.levels,
    this.durationUs = 0,
    this.levelsDurationUs = 0,
  }) : secondary = secondary ?? primary,
       super(repaint: clock);

  final double progress;
  final KStrandsLook look;
  final Color primary;
  final Color secondary;
  final Color surface;
  final StrandsPaintCache cache;
  final SeekClock clock;
  final bool showThumb;
  final bool playing;
  final bool reduceMotion;

  /// Contrast-stretched levels (0..255), or null when unavailable.
  final Uint8List? levels;
  final int durationUs;
  final int levelsDurationUs;

  @override
  void paint(Canvas canvas, Size size) {
    final glow = look.glowSigma;
    if (glow > 0) {
      canvas.saveLayer(
        seekGlowBounds(size, glow),
        seekGlowLayerPaint(glow, primary),
      );
      _paintBody(canvas, size);
      canvas.restore();
    }
    _paintBody(canvas, size);
  }

  void _paintBody(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    final cy = h / 2;
    final clampedProgress = progress.clamp(0.0, 1.0);
    final playX = w * clampedProgress;
    final still = look.motion == KSquiggleMotion.still || reduceMotion;
    final steps = math.max(80, (w / 3).floor());
    final envData = look.motion == KSquiggleMotion.music
        ? cache.envelope(
            levels,
            steps: steps,
            durationUs: durationUs,
            levelsDurationUs: levelsDurationUs > 0
                ? levelsDurationUs
                : durationUs,
          )
        : null;
    final effectiveMusic = envData != null;

    final maxAmp = math.min(h * look.amplitude.bandShare, cy - 2.0);
    final visualEnergy = still
        ? 1.0
        : strandsPausedAmplitudeFloor +
              (1.0 - strandsPausedAmplitudeFloor) * clock.energy;
    final motionTime = still ? 0.0 : clock.time;

    final headIdx = (clampedProgress * steps).round().clamp(0, steps);
    final headLevel = effectiveMusic ? envData[headIdx] : 0.5;
    final pulse = (!still && playing && effectiveMusic)
        ? strandsMusicPulse(headLevel, motionTime)
        : 1.0;

    final pinchOn = look.thumb == KSeekThumb.dot || look.pinch;
    final strandCount = look.count.value;

    for (var sIdx = 0; sIdx < strandCount; sIdx++) {
      final spec = _strandSpecs[sIdx];
      final path = cache.paths[sIdx]..reset();
      final ph = spec.phase + motionTime * spec.speed;
      final strandScale = maxAmp * spec.ampScale * visualEnergy * pulse;

      for (var i = 0; i <= steps; i++) {
        final t = i / steps;
        final x = t * w;
        final env = effectiveMusic
            ? (0.12 + 0.88 * envData[i])
            : strandsProceduralEnvelope(t);
        final harmonic =
            math.sin(t * math.pi * 2 * spec.freq - ph) *
            (0.78 +
                0.22 *
                    math.cos(t * math.pi * 2 * (spec.freq * 0.43) + ph * 0.6));
        final pinch = pinchOn ? strandsPinchFactor(x, playX) : 1.0;
        final y = cy + harmonic * env * strandScale * pinch;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
    }

    final gradShader = look.fill == KStrandsFill.gradient
        ? cache.gradient(w, primary, secondary)
        : null;

    void paintHalf({required bool played}) {
      final alphaMul = played ? 1.0 : _restAlpha;
      for (var sIdx = 0; sIdx < strandCount; sIdx++) {
        final spec = _strandSpecs[sIdx];
        final paint = cache.stroke..strokeWidth = spec.width;
        final strandAlpha = spec.alpha * alphaMul;

        switch (look.fill) {
          case KStrandsFill.solid:
            paint
              ..shader = null
              ..color = primary.withValues(alpha: strandAlpha);
          case KStrandsFill.gradient:
            paint
              ..shader = gradShader
              ..color = Color.fromRGBO(255, 255, 255, strandAlpha);
          case KStrandsFill.perStrand:
            final frac = strandCount <= 1 ? 0.0 : sIdx / (strandCount - 1);
            final blended = Color.lerp(primary, secondary, frac)!;
            paint
              ..shader = null
              ..color = blended.withValues(alpha: strandAlpha);
        }
        canvas.drawPath(cache.paths[sIdx], paint);
      }
    }

    if (playX > 0) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, playX, h));
      paintHalf(played: true);
      canvas.restore();
    }
    if (playX < w) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(playX, 0, w - playX, h));
      paintHalf(played: false);
      canvas.restore();
    }

    if (!showThumb || look.thumb == KSeekThumb.none) return;

    final thumbColor = look.fill == KStrandsFill.solid
        ? primary
        : Color.lerp(primary, secondary, clampedProgress)!;
    final fill = cache.fill;

    if (look.thumb == KSeekThumb.bar) {
      final barHeight = maxAmp * 1.76;
      fill.color = thumbColor;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(playX, cy),
            width: 3.0,
            height: barHeight,
          ),
          const Radius.circular(1.5),
        ),
        fill,
      );
    } else if (look.thumb == KSeekThumb.dot) {
      final beat = (!still && playing && effectiveMusic)
          ? strandsDotBeat(headLevel, motionTime)
          : 0.0;
      final r = 6.0 + beat * 1.6;
      if (beat > 0.02) {
        fill.color = thumbColor.withValues(alpha: 0.14 + beat * 0.22);
        canvas.drawCircle(Offset(playX, cy), r + 3.5 + beat * 5.5, fill);
      }
      fill.color = surface;
      canvas.drawCircle(Offset(playX, cy), r + 2.4, fill);
      fill.color = thumbColor;
      canvas.drawCircle(Offset(playX, cy), r, fill);
    }
  }

  @override
  bool shouldRepaint(StrandsPainter old) =>
      old.progress != progress ||
      old.look != look ||
      old.primary != primary ||
      old.secondary != secondary ||
      old.surface != surface ||
      old.showThumb != showThumb ||
      old.playing != playing ||
      old.reduceMotion != reduceMotion ||
      !identical(old.levels, levels) ||
      old.durationUs != durationUs ||
      old.levelsDurationUs != levelsDurationUs;
}
