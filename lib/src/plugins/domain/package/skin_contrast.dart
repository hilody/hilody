import 'dart:math' as math;

import 'lyrics_spec.dart';

/// WCAG 2 contrast over colours as `0xRRGGBB`, for the readers, which cannot
/// import Flutter. `contrastRatio` of `hilody_ui` is the same formula.

double _linear(int channel) {
  final c = channel / 255;
  return c <= 0.03928
      ? c / 12.92
      : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

double _luminance(int rgb) =>
    0.2126 * _linear(rgb >> 16 & 0xFF) +
    0.7152 * _linear(rgb >> 8 & 0xFF) +
    0.0722 * _linear(rgb & 0xFF);

/// Contrast ratio of two opaque colours (1 to 21).
double skinContrast(int a, int b) {
  final la = _luminance(a), lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// [over] at [alpha] on the opaque [under].
int skinBlend(int over, double alpha, int under) {
  int channel(int shift) =>
      (((over >> shift & 0xFF) * alpha) +
              ((under >> shift & 0xFF) * (1 - alpha)))
          .round();
  return channel(16) << 16 | channel(8) << 8 | channel(0);
}

/// The lowest contrast of [colour] over [grounds].
double lowestContrast(int colour, Iterable<int> grounds) =>
    grounds.map((ground) => skinContrast(colour, ground)).reduce(math.min);

/// The ground of a code skin as colours are measured on it: each stop and
/// seven points on the way to the next, where the middle may read worse than
/// both ends.
List<int> codeGroundSteps(List<int> stops) => [
  for (var i = 0; i < stops.length; i++) ...[
    if (i > 0)
      for (var k = 1; k < 8; k++) skinBlend(stops[i], k / 8, stops[i - 1]),
    stops[i],
  ],
];

/// [ground] as [texture] paints [pattern] behind the letters. `guides` is a
/// rule beside the words, never behind them.
List<int> codeTexturedGrounds(
  List<int> ground,
  CodeTexture? texture,
  int? pattern,
) => [
  if (texture != null && texture != CodeTexture.guides && pattern != null)
    for (final under in ground)
      skinBlend(pattern, codeTextureDensity(texture), under),
];
