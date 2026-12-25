import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'seek_look.dart';

/// Height of the bar thumb of the flat track, and the least it overhangs the
/// track on each side.
const double flatThumbBarHeight = 16;
const double squiggleThumbBarHeight = 20;
const double seekThumbBarWidth = 4;

/// The soft halo of a dot of radius [r] on a beat of 0..1 (strands and
/// squiggle). [paint] is reused: only its colour changes.
void paintSeekDotGlow(
  Canvas canvas,
  Paint paint, {
  required Offset centre,
  required double r,
  required double beat,
  required Color colour,
}) {
  if (beat <= 0.02) return;
  paint.color = colour.withValues(alpha: 0.14 + beat * 0.22);
  canvas.drawCircle(centre, r + 3.5 + beat * 5.5, paint);
}

/// Draws the thumb of a squiggle or flat bar centred at ([x], [cy]) on a track
/// [trackThickness] thick. Bar: 4 x [barHeight] (taller when the track is
/// thick); dot: [primary] with a ring in [ring], grown and haloed on a [beat]
/// of 0..1; none: nothing. [paint] is reused: its colour changes, nothing else.
void paintSeekThumb(
  Canvas canvas,
  Paint paint, {
  required KSeekThumb thumb,
  required double x,
  required double cy,
  required double trackThickness,
  required double barHeight,
  required Color primary,
  required Color ring,
  double beat = 0,
}) {
  switch (thumb) {
    case KSeekThumb.none:
      return;
    case KSeekThumb.bar:
      final h = math.max(barHeight, trackThickness + 8);
      paint.color = primary;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            x - seekThumbBarWidth / 2,
            cy - h / 2,
            seekThumbBarWidth,
            h,
          ),
          const Radius.circular(2),
        ),
        paint,
      );
    case KSeekThumb.dot:
      final centre = Offset(x, cy);
      final r = math.max(6.5, trackThickness / 2 + 2.5) + beat * 1.6;
      paintSeekDotGlow(
        canvas,
        paint,
        centre: centre,
        r: r,
        beat: beat,
        colour: primary,
      );
      paint.color = ring;
      canvas.drawCircle(
        centre,
        math.max(8, trackThickness / 2 + 4) + beat * 1.6,
        paint,
      );
      paint.color = primary;
      canvas.drawCircle(centre, r, paint);
  }
}
