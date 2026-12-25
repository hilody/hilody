import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';

import 'k_seek_skin.dart';
import 'seek_clock.dart';
import 'skin_loudness.dart';
import 'skin_particles.dart';
import 'strands_envelope.dart' show strandsDotBeat;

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
    this.slope = 0,
    this.loudness,
    this.music,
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

  /// Slope of the track at the position: a bob moves across it.
  final double slope;

  /// Loudness 0..1 at the position; null without a waveform.
  final double? loudness;

  /// Eases [loudness] across frames; null takes it as it is.
  final SkinLoudness? music;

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
    final music = (this.music ?? SkinLoudness())
      ..advance(time, loudness, snap: clock?.isFrozen ?? false);
    final emitter = skin.emitter;
    // Particles of the whole bar have no place on a bent one: their count would
    // pile up at the thumb.
    if (emitter != null && !(emitter.overBar && head != null)) {
      final follow =
          skinFollowQuiet + (skinFollowLoud - skinFollowQuiet) * music.level;
      _particles(
        canvas,
        size,
        emitter,
        time,
        energy,
        rateScale: emitter.followMusic ? 1 + music.weight * (follow - 1) : 1,
      );
    }
    final thumb = skin.thumb;
    final rect = thumbRect(size);
    if (thumb != null && rect != null && showThumb) {
      canvas.save();
      // Zero at rest, when paused and settled, and with reduced motion.
      final strength = motion ? energy.toDouble() : 0.0;
      final lift = strength * _wave(capSkinMotion(thumb.bob, skinMaxBob), time);
      // The sway starts a radian into its cycle, so it is not in step with the
      // bob.
      final angle =
          turn +
          strength *
              _wave(capSkinMotion(thumb.sway, skinMaxSway), time, 1) *
              math.pi /
              180;
      // Full size on the loudest beat and smaller from there, so it never
      // outgrows its box.
      // The growth is where the song is, not motion: it holds at rest too.
      final scale =
          skinGrowAt(thumb.grow, progress) *
          (1 -
              thumb.pulse.clamp(0.0, skinMaxPulse) *
                  music.weight *
                  (strength -
                      strandsDotBeat(music.level, time, energy: strength)));
      // Up from where it stands and back, straight up on a bent track too.
      final bounce = capSkinBounce(thumb.bounce);
      final hop = bounce == null
          ? 0.0
          : strength *
                music.weight *
                music.level *
                bounce.amount *
                math.sin(math.pi * time / bounce.seconds).abs();
      // Each skipped at zero, so a still thumb paints exactly as without it.
      if (lift != 0 || hop != 0) {
        canvas.translate(lift * math.sin(slope), -lift * math.cos(slope) - hop);
      }
      if (angle != 0 || scale != 1) {
        final at = _head(size);
        canvas.translate(at.dx, at.dy);
        if (angle != 0) canvas.rotate(angle);
        if (scale != 1) canvas.scale(scale);
        canvas.translate(-at.dx, -at.dy);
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

  static double _wave(KSkinMotion? motion, double time, [double phase = 0]) =>
      motion == null
      ? 0
      : motion.amount * math.sin(2 * math.pi * time / motion.seconds + phase);

  void _particles(
    Canvas canvas,
    Size size,
    KSkinEmitter emitter,
    double time,
    double energy, {
    required double rateScale,
  }) {
    var Offset(dx: x, dy: y) = _head(size);
    var spread = 0.0;
    if (emitter.overBar) {
      x = inset;
      spread = size.width - 2 * inset;
      // The edge the band shows: the layer shifts the overlay by the baseline.
      final down = emitter.velocityY.$1 + emitter.velocityY.$2 >= 0;
      y = (down ? 0 : size.height) - skin.baselineShift;
    }
    final spawn = playing && motion && showThumb;
    if (!motion || (energy <= 0 && !spawn)) {
      particles.clear();
      particles.lastTime = time;
      return;
    }
    if (clock?.isFrozen ?? false) {
      if (spawn) {
        particles.warmUpIfNeeded(
          time,
          emitter,
          x: x,
          y: y,
          rateScale: rateScale,
          spread: spread,
        );
      } else {
        particles.clear();
        particles.lastTime = time;
      }
    } else {
      final dt = math.max(0.0, time - particles.lastTime);
      particles.lastTime = time;
      particles.step(
        dt,
        emitter,
        spawn: spawn,
        x: x,
        y: y,
        rateScale: rateScale,
        spread: spread,
      );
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
      old.slope != slope ||
      old.loudness != loudness ||
      old.inset != inset ||
      old.playing != playing ||
      old.motion != motion ||
      old.showThumb != showThumb ||
      !identical(old.particles, particles) ||
      !identical(old.clock, clock);
}
