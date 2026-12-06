import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Stops [readableGradientStops] gives, at most.
const maxGradientStops = 4;

/// WCAG contrast the page's text keeps against every stop.
const _minTextContrast = 4.5;

/// WCAG contrast (1.4.11) non-text UI (icons, focus ring) keeps.
const _minNonTextContrast = 3.0;

/// Tint of the cover colours over the base, before any lowering for contrast.
const _darkTint = 0.45, _lightTint = 0.35, _tintStep = 0.05;

/// Translucent gradient stops of a cover's [palette], to paint over [base],
/// each faint enough that both [onSurface] (titles) and [onSurfaceVariant]
/// (artist line, durations) keep a contrast of at least 4.5:1 on the blend:
/// the tint starts at 0.45 (dark) or 0.35 (light) and drops in 0.05 steps
/// until the contrast holds (down to fully transparent). Two to four stops:
/// one colour gives itself and a shade of it toward the surface. An empty
/// palette gives two transparent stops.
///
/// [nonText] are colours that are never text (a filled icon, a focus ring):
/// they only need the WCAG 3:1 of non-text UI on the blend, not 4.5:1. Text
/// inks must never be passed here. Holding an accent such as `primary` at 4.5
/// would cut every dark stop to near transparent in a light theme. Empty by
/// default.
List<Color> readableGradientStops(
  List<Color> palette, {
  required Color base,
  required Color onSurface,
  required Color onSurfaceVariant,
  required Brightness brightness,
  List<Color> nonText = const [],
}) {
  if (palette.isEmpty) return const [Color(0x00000000), Color(0x00000000)];
  final dark = brightness == Brightness.dark;
  final colors = palette.length == 1
      ? [palette.first, _shade(palette.first, dark)]
      : palette.take(maxGradientStops).toList();
  final opaqueBase = base.withValues(alpha: 1);
  return [
    for (final color in colors)
      _readableTint(
        color,
        opaqueBase,
        [onSurface, onSurfaceVariant],
        nonText,
        dark ? _darkTint : _lightTint,
      ),
  ];
}

Color _readableTint(
  Color color,
  Color base,
  List<Color> texts,
  List<Color> nonText,
  double start,
) {
  // Steps counted as integers so 0.05 steps do not drift to a tiny positive.
  final steps = (start / _tintStep).round();
  for (var i = steps; i > 0; i--) {
    final tint = color.withValues(alpha: i * _tintStep);
    final blend = Color.alphaBlend(tint, base);
    if (texts.every((t) => _contrast(t, blend) >= _minTextContrast) &&
        nonText.every((t) => _contrast(t, blend) >= _minNonTextContrast)) {
      return tint;
    }
  }
  return color.withValues(alpha: 0);
}

/// [color] 12 points (of 100) of lightness toward the surface: darker on a
/// dark theme, lighter on a light one, so a one-colour gradient fades out.
Color _shade(Color color, bool dark) {
  final hsl = HSLColor.fromColor(color);
  final lightness = (hsl.lightness + (dark ? -0.12 : 0.12)).clamp(0.0, 1.0);
  return hsl.withLightness(lightness).toColor();
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
