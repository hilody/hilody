import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  const palette = [
    Color(0xFFFF0000),
    Color(0xFF00FF00),
    Color(0xFF0000FF),
    Color(0xFFFFFF00),
  ];

  for (final brightness in Brightness.values) {
    final scheme = buildKanaruTheme(brightness: brightness).colorScheme;
    final base = scheme.surfaceContainerHigh;

    List<Color> stops({List<Color>? also}) => readableGradientStops(
      palette,
      base: base,
      onSurface: scheme.onSurface,
      onSurfaceVariant: scheme.onSurfaceVariant,
      brightness: brightness,
      alsoReadable: also ?? const [],
    );

    test('an extra colour keeps 4.5:1 on every stop (${brightness.name})', () {
      for (final stop in stops(also: [scheme.primary])) {
        final blend = Color.alphaBlend(stop, base);
        expect(_contrast(scheme.primary, blend), greaterThanOrEqualTo(4.5));
        expect(_contrast(scheme.onSurface, blend), greaterThanOrEqualTo(4.5));
      }
    });

    test(
      'an extra colour never makes a stop stronger (${brightness.name})',
      () {
        final plain = stops(), extra = stops(also: [scheme.primary]);
        for (var i = 0; i < plain.length; i++) {
          expect(extra[i].a, lessThanOrEqualTo(plain[i].a));
        }
      },
    );

    test('default is the same as an empty list (${brightness.name})', () {
      expect(
        readableGradientStops(
          palette,
          base: base,
          onSurface: scheme.onSurface,
          onSurfaceVariant: scheme.onSurfaceVariant,
          brightness: brightness,
        ),
        stops(),
      );
    });
  }
}
