import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Opacity of the white line ink (second / third line) on the card.
const blurredCoverLineAlpha = 0.85;

/// First scrim alpha tried on a light / dark theme, and the step and the
/// ceiling of the search.
const _lightStart = 0.40, _darkStart = 0.50, _step = 0.05, _maxAlpha = 0.90;

/// WCAG contrast every ink keeps on the scrim.
const _minContrast = 4.5;

/// Alpha of the black scrim laid over a blurred cover so that the white
/// foreground reads on the brightest colour of [palette]: the smallest alpha
/// from 0.40 (light theme) or 0.50 (dark theme), in 0.05 steps up to 0.90,
/// where white, white at [blurredCoverLineAlpha] over that background and
/// every colour of [inks] keep 4.5:1. 0.90 when none does. An empty palette
/// gives the start value.
double blurredCoverScrimAlpha(
  List<Color> palette, {
  required Brightness brightness,
  List<Color> inks = const [],
}) {
  final start = brightness == Brightness.dark ? _darkStart : _lightStart;
  if (palette.isEmpty) return start;
  final brightest = palette
      .map((c) => c.withValues(alpha: 1))
      .reduce((a, b) => b.computeLuminance() > a.computeLuminance() ? b : a);
  const white = Color(0xFFFFFFFF), black = Color(0xFF000000);
  // Steps counted as integers so 0.05 steps do not drift.
  final from = (start / _step).round(), to = (_maxAlpha / _step).round();
  for (var i = from; i <= to; i++) {
    final alpha = i * _step;
    final bg = Color.alphaBlend(black.withValues(alpha: alpha), brightest);
    final line = Color.alphaBlend(
      white.withValues(alpha: blurredCoverLineAlpha),
      bg,
    );
    if ([white, ...inks].every((c) => _contrast(c, bg) >= _minContrast) &&
        _contrast(line, bg) >= _minContrast) {
      return alpha;
    }
  }
  return _maxAlpha;
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}
