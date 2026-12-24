import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';

import 'k_seek_skin.dart';
import 'seek_clock.dart';
import 'skin_particles.dart';

final Paint _particlePaint = Paint()..filterQuality = FilterQuality.medium;

/// Draws what a skin puts on top of the track: the particles, then the
/// thumb, both in the band box this painter gets (the layer clips and shifts
/// it). The position is `inset + (width - 2 * inset) * progress`, the band
/// centre line is the vertical centre; the baseline shift is the layer's.
///
/// It repaints on [clock] ticks (no widget rebuild per frame). It advances
/// [particles] while painting, by the clock time since its last paint.
class SkinOverlayPainter extends CustomPainter {
  SkinOverlayPainter({
    required this.skin,
    required this.thumbTint,
    required this.emitterTint,
    this.thumbRecolor = const {},
    required this.progress,
    required this.inset,
    required this.playing,
    required this.motion,
    required this.showThumb,
    required this.particles,
    this.clock,
    this.head,
    this.turn = 0,
  }) : super(repaint: clock);

  final KSeekSkin skin;
  final Color? thumbTint;
  final Color? emitterTint;

  /// Resolved colours of the thumb's recolor names (an animated vector thumb).
  final Map<String, Color> thumbRecolor;

  /// 0..1 over the width minus [inset] at each side.
  final double progress;
  final double inset;

  /// Playing: the sprite runs and particles spawn (with [motion]).
  final bool playing;

  /// False with reduced motion or `animate: false`: paused frame, no
  /// particles.
  final bool motion;

  /// The thumb is drawn (a seekable bar).
  final bool showThumb;
  final SkinParticles particles;
  final SeekClock? clock;

  /// Where the position lies, instead of [progress] along the centre line.
  final Offset? head;

  /// Rotation of the thumb about the position.
  final double turn;

  Offset _head(Size size) =>
      head ??
      Offset(
        inset + (size.width - 2 * inset) * progress.clamp(0.0, 1.0),
        size.height / 2,
      );

  /// Where the thumb of [skin] is drawn in a box of [size]: capped, anchored
  /// at the position. Null without a thumb.
  Rect? thumbRect(Size size) {
    final thumb = skin.thumb;
    if (thumb == null) return null;
    final capped = capSkinThumbSize(thumb.size);
    final ax = thumb.anchor.dx.clamp(0.0, 1.0);
    final ay = thumb.anchor.dy.clamp(0.0, 1.0);
    final Offset(dx: x, dy: cy) = _head(size);
    return Rect.fromLTWH(
      x - ax * capped.width,
      cy - ay * capped.height,
      capped.width,
      capped.height,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final time = clock?.time ?? 0;
    final energy = clock?.energy ?? (playing && motion ? 1 : 0);
    final emitter = skin.emitter;
    if (emitter != null) _particles(canvas, size, emitter, time, energy);
    final thumb = skin.thumb;
    final rect = thumbRect(size);
    if (thumb != null && rect != null && showThumb) {
      canvas.save();
      // Skipped when straight, so those bars paint exactly as without a turn.
      if (turn != 0) {
        final at = _head(size);
        canvas
          ..translate(at.dx, at.dy)
          ..rotate(turn)
          ..translate(-at.dx, -at.dy);
      }
      thumb.paint(
        canvas,
        rect,
        time: time,
        playing: playing,
        motion: motion,
        tint: thumbTint,
        recolorColours: thumbRecolor,
      );
      canvas.restore();
    }
  }

  void _particles(
    Canvas canvas,
    Size size,
    KSkinEmitter emitter,
    double time,
    double energy,
  ) {
    final Offset(dx: x, dy: y) = _head(size);
    final spawn = playing && motion && showThumb;
    if (!motion || (energy <= 0 && !spawn)) {
      particles.clear();
      particles.lastTime = time;
      return;
    }
    if (clock?.isFrozen ?? false) {
      if (spawn) {
        particles.warmUpIfNeeded(time, emitter, x: x, y: y);
      } else {
        particles.clear();
        particles.lastTime = time;
      }
    } else {
      final dt = math.max(0.0, time - particles.lastTime);
      particles.lastTime = time;
      particles.step(dt, emitter, spawn: spawn, x: x, y: y);
    }
    final capped = capSkinSize(emitter.size);
    final tint = emitterTint;
    _particlePaint.colorFilter = skinTintFilter(tint);
    final image = emitter.image;
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final dst = Rect.fromCenter(
      center: Offset.zero,
      width: capped.width,
      height: capped.height,
    );
    for (var i = 0; i < particles.count; i++) {
      final o = i * skinParticleStride;
      final life = particles.data[o + 4] / particles.data[o + 5];
      final alpha = (emitter.fade ? 1 - life : 1.0) * energy;
      _particlePaint.color = Color.fromRGBO(255, 255, 255, alpha.clamp(0, 1));
      canvas
        ..save()
        ..translate(particles.data[o], particles.data[o + 1])
        ..rotate(particles.data[o + 6] * math.pi / 180)
        ..drawImageRect(image, src, dst, _particlePaint)
        ..restore();
    }
    _particlePaint.colorFilter = null;
  }

  @override
  bool shouldRepaint(SkinOverlayPainter old) =>
      old.skin != skin ||
      old.thumbTint != thumbTint ||
      old.emitterTint != emitterTint ||
      !mapEquals(old.thumbRecolor, thumbRecolor) ||
      old.progress != progress ||
      old.head != head ||
      old.turn != turn ||
      old.inset != inset ||
      old.playing != playing ||
      old.motion != motion ||
      old.showThumb != showThumb ||
      !identical(old.particles, particles) ||
      !identical(old.clock, clock);
}
