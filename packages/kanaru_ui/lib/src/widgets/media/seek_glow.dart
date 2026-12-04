import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// The paint of the glow layer: what is drawn into it is blurred by [sigma]
/// and turned into [colour] at 0.9 (the silhouette of the track, rest line
/// included). Draw the body into a `saveLayer` with it, then draw it again
/// normally.
Paint seekGlowLayerPaint(double sigma, Color colour) => Paint()
  ..imageFilter = ui.ImageFilter.blur(
    sigmaX: sigma,
    sigmaY: sigma,
    tileMode: TileMode.decal,
  )
  ..colorFilter = ColorFilter.mode(
    colour.withValues(alpha: 0.9),
    BlendMode.srcIn,
  );
