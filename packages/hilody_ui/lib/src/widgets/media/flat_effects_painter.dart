import 'dart:math' as math;

import 'seek_glow.dart';

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'flat_geometry.dart';
import 'seek_clock.dart';
import 'seek_look.dart';
import 'seek_thumb_painter.dart';

/// Paints the flat seek bar: track, played part (one colour or a gradient),
/// one effect from [KFlatEffect] while the [clock] has energy, and the thumb.
///
/// Reuses its paints, shaders and particle pool: a frame allocates no list,
/// path or shader (a comet's fade shader changes only while the energy
/// does), except while the track grows or the width changes: the dot / dash
/// pattern is then laid out again. Repaints on the [clock] without a widget
/// rebuild.
class FlatSeekPainter extends CustomPainter {
  FlatSeekPainter({
    required this.progress,
    this.playedProgress,
    required this.thickness,
    required this.look,
    required this.primary,
    required this.tertiary,
    required this.surface,
    required this.showThumb,
    required this.cache,
    this.clock,
  }) : super(repaint: clock);

  /// Where the thumb stands, 0..1.
  final double progress;

  /// Where the played part ends; [progress] when null.
  final double? playedProgress;

  /// Track thickness now, including the grow on hover and its animation.
  final double thickness;
  final KFlatLook look;
  final Color primary;
  final Color tertiary;
  final Color surface;
  final bool showThumb;

  /// What survives from frame to frame (see [FlatPaintCache]).
  final FlatPaintCache cache;

  /// Null: no effect runs (the plain bar).
  final SeekClock? clock;

  static const double _shinePeriod = 2.4;
  static const double _shineHalf = 30;
  static const double _glowPad = 13;

  FlatPaintCache get _c => cache;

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
    _c.bind(primary, tertiary);
    final geo = FlatGeometry(
      size: size,
      progress: progress,
      playedProgress: playedProgress,
      thickness: thickness,
    );
    final energy = look.effect == KFlatEffect.off
        ? 0.0
        : (clock?.energy ?? 0.0);
    final r = Radius.circular(thickness / 2);
    // Dots / dashes: the same pattern from the bar's start for the rest and
    // (clipped at the position) for the played part.
    final pattern = look.stroke == KFlatStroke.solid
        ? null
        : _c.patternFor(size.width, thickness, look.stroke, geo.cy).path;

    _c.paint
      ..shader = null
      ..color = primary.withValues(alpha: 0.24);
    if (pattern == null) {
      canvas.drawRRect(RRect.fromRectAndRadius(geo.track, r), _c.paint);
    } else {
      canvas.drawPath(pattern, _c.paint);
    }

    if (geo.played.width > 0) {
      final played = RRect.fromRectAndRadius(geo.played, r);
      // A pattern is limited by its own shapes: its played part is clipped at
      // the position over the whole box height, so a dot taller than the track
      // (thin track, 3 dp dots) stays whole.
      final box = pattern == null
          ? geo.played
          : Rect.fromLTRB(0, 0, geo.played.right, size.height);
      if (look.effect == KFlatEffect.comet && energy > 0) {
        _paintComet(canvas, played, box, energy, pattern);
      } else {
        _c.paint
          ..shader = look.played == KFlatPlayed.gradient
              ? _gradientFor(geo.track.width)
              : null
          ..color = primary;
        if (pattern == null) {
          canvas.drawRRect(played, _c.paint);
        } else {
          canvas
            ..save()
            ..clipRect(box)
            ..drawPath(pattern, _c.paint)
            ..restore();
        }
        _c.paint.shader = null;
      }
      if (look.effect == KFlatEffect.shine &&
          energy > 0 &&
          geo.played.width > 4) {
        _paintShine(canvas, played, geo, box, energy, pattern);
      }
    }
    if (look.effect == KFlatEffect.comet && energy > 0) {
      _paintGlow(canvas, geo, energy);
    }
    _paintSparks(canvas, geo, energy);

    if (showThumb) {
      final dot = look.thumb == KSeekThumb.dot;
      paintSeekThumb(
        canvas,
        _c.paint,
        thumb: look.thumb,
        x: dot ? geo.thumbX : geo.barX,
        cy: geo.cy,
        trackThickness: thickness,
        barHeight: flatThumbBarHeight,
        primary: primary,
        ring: surface,
      );
    }
  }

  /// Limits drawing to the played part: its rounded bar, or the dots / dashes
  /// of [pattern] up to the position.
  void _clipPlayed(Canvas canvas, RRect played, Rect rect, Path? pattern) {
    if (pattern == null) {
      canvas.clipRRect(played);
    } else {
      canvas
        ..clipRect(rect)
        ..clipPath(pattern);
    }
  }

  ui.Shader _gradientFor(double width) {
    if (_c.gradient == null || _c.gradientWidth != width) {
      _c.gradientWidth = width;
      _c.gradient = ui.Gradient.linear(
        Offset.zero,
        Offset(math.max(width, 1), 0),
        [primary, tertiary],
      );
    }
    return _c.gradient!;
  }

  /// The played part fading in from the start: a unit gradient stretched to
  /// the played width.
  void _paintComet(
    Canvas canvas,
    RRect played,
    Rect rect,
    double energy,
    Path? pattern,
  ) {
    final level = (energy * 32).round();
    if (_c.comet == null || level != _c.cometLevel) {
      _c.cometLevel = level;
      _c.comet = ui.Gradient.linear(Offset.zero, const Offset(1, 0), [
        primary.withValues(alpha: 1 - 0.8 * level / 32),
        primary,
      ]);
    }
    canvas.save();
    _clipPlayed(canvas, played, rect, pattern);
    canvas.scale(rect.width, 1);
    _c.paint
      ..color = const Color(0xFF000000)
      ..shader = _c.comet;
    canvas.drawRect(Rect.fromLTRB(0, rect.top, 1, rect.bottom), _c.paint);
    _c.paint.shader = null;
    canvas.restore();
  }

  void _paintShine(
    Canvas canvas,
    RRect played,
    FlatGeometry geo,
    Rect box,
    double energy,
    Path? pattern,
  ) {
    final time = clock?.time ?? 0;
    final u = (time % _shinePeriod) / _shinePeriod;
    final x = u * (geo.played.width + 2 * _shineHalf) - _shineHalf;
    _c.shine ??= ui.Gradient.linear(
      const Offset(-_shineHalf, 0),
      const Offset(_shineHalf, 0),
      const [Color(0x00FFFFFF), Color(0xA6FFFFFF), Color(0x00FFFFFF)],
      const [0, 0.5, 1],
    );
    canvas.save();
    _clipPlayed(canvas, played, box, pattern);
    canvas.translate(x, 0);
    _c.paint
      ..shader = _c.shine
      ..color = Color.fromRGBO(255, 255, 255, energy);
    canvas.drawRect(
      Rect.fromLTRB(-_shineHalf, box.top, _shineHalf, box.bottom),
      _c.paint,
    );
    _c.paint.shader = null;
    canvas.restore();
  }

  /// Glow around the head from one radial gradient, then the solid head.
  void _paintGlow(Canvas canvas, FlatGeometry geo, double energy) {
    final radius = thickness / 2 + _glowPad;
    _c.glow ??= ui.Gradient.radial(Offset.zero, 1, [
      primary.withValues(alpha: 0.9),
      primary.withValues(alpha: 0),
    ]);
    canvas
      ..save()
      ..translate(geo.headX, geo.cy)
      ..scale(radius);
    _c.paint
      ..shader = _c.glow
      ..color = Color.fromRGBO(0, 0, 0, energy);
    canvas.drawCircle(Offset.zero, 1, _c.paint);
    _c.paint.shader = null;
    canvas.restore();
    _c.paint.color = primary;
    canvas.drawCircle(Offset(geo.headX, geo.cy), thickness / 2 + 1, _c.paint);
  }

  void _paintSparks(Canvas canvas, FlatGeometry geo, double energy) {
    if (look.effect != KFlatEffect.sparks || energy <= 0) {
      _c.clearSparks();
      _c.lastTime = clock?.time ?? 0;
      return;
    }
    final time = clock?.time ?? 0;
    if (clock?.isFrozen ?? false) {
      _c.warmUpSparks(
        time: time,
        headX: geo.headX,
        headY: geo.cy,
        emit: energy,
      );
    } else {
      final dt = (time - _c.lastTime).clamp(0.0, 0.1);
      _c.lastTime = time;
      _c.pool.step(dt, headX: geo.headX, headY: geo.cy, emit: energy);
    }
    _c.paint.shader = null;
    for (var i = 0; i < _c.pool.count; i++) {
      _c.paint.color = primary.withValues(
        alpha: _c.pool.remaining(i) * 0.9 * energy,
      );
      canvas.drawCircle(
        Offset(_c.pool.x(i), _c.pool.y(i)),
        _c.pool.radius(i),
        _c.paint,
      );
    }
  }

  @override
  bool shouldRepaint(FlatSeekPainter old) =>
      old.progress != progress ||
      old.playedProgress != playedProgress ||
      old.thickness != thickness ||
      old.look != look ||
      old.primary != primary ||
      old.tertiary != tertiary ||
      old.surface != surface ||
      old.showThumb != showThumb ||
      old.clock != clock ||
      old.cache != cache;
}
