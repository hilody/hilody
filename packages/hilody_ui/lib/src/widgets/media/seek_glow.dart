import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'k_seek_skin.dart' show skinGlowMax;

/// The paint of the glow layer: what is drawn into it is blurred by [sigma]
/// and turned into [colour] at 0.9 (the silhouette of the track, rest line
/// included). Draw the body into a `saveLayer` with it, then draw it again
/// normally.
Paint seekGlowLayerPaint(double sigma, Color colour) => Paint()
  ..imageFilter = ui.ImageFilter.blur(
    sigmaX: seekGlowSigma(sigma),
    sigmaY: seekGlowSigma(sigma),
    tileMode: TileMode.decal,
  )
  ..colorFilter = ColorFilter.mode(
    colour.withValues(alpha: 0.9),
    BlendMode.srcIn,
  );

/// [sigma] held to what a skin may ask for (glow 16 = sigma 8).
double seekGlowSigma(double sigma) => sigma.clamp(0.0, skinGlowMax / 2);

/// The bounds of the glow layer: the painter box widened by 3 sigma at each
/// side, so a backend that clips the blur to the layer bounds never cuts the
/// halo inside the box (the host's clip still ends it at the band edge).
Rect seekGlowBounds(Size size, double sigma) {
  final pad = 3 * seekGlowSigma(sigma);
  return Rect.fromLTRB(-pad, 0, size.width + pad, size.height);
}
