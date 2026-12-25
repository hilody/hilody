import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';

import 'seek_clock.dart';
import 'seek_glow.dart';
import 'seek_thumb_painter.dart';
import 'seek_look.dart';
import 'strands_envelope.dart';

export 'strands_envelope.dart';

/// Opacity multiplier of the unplayed right half.
const double _restAlpha = 0.26;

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

    final maxAmp = math.max(
      0.0,
      math.min(h * look.amplitude.bandShare, cy - 2.0),
    );
    final energy = still ? 0.0 : clock.energy;
    final visualEnergy = still
        ? 1.0
        : strandsPausedAmplitudeFloor +
              (1.0 - strandsPausedAmplitudeFloor) * energy;
    final motionTime = still ? 0.0 : clock.time;

    final headIdx = (clampedProgress * steps).round().clamp(0, steps);
    final headLevel = effectiveMusic ? envData[headIdx] : 0.5;
    final pulse = (!still && effectiveMusic && energy > 0)
        ? strandsMusicPulse(headLevel, motionTime, energy: energy)
        : 1.0;

    final pinchOn = look.thumb == KSeekThumb.dot || look.pinch;
    final strandCount = look.count.value;

    for (var sIdx = 0; sIdx < strandCount; sIdx++) {
      final spec = strandSpecs[sIdx];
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
        final spec = strandSpecs[sIdx];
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
      if (barHeight <= 0) return;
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
      final beat = (!still && effectiveMusic && energy > 0)
          ? strandsDotBeat(headLevel, motionTime, energy: energy)
          : 0.0;
      final r = 6.0 + beat * 1.6;
      paintSeekDotGlow(
        canvas,
        fill,
        centre: Offset(playX, cy),
        r: r,
        beat: beat,
        colour: thumbColor,
      );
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
      old.cache != cache ||
      old.clock != clock ||
      old.showThumb != showThumb ||
      old.playing != playing ||
      old.reduceMotion != reduceMotion ||
      !identical(old.levels, levels) ||
      old.durationUs != durationUs ||
      old.levelsDurationUs != levelsDurationUs;
}
