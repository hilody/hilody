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
      nonText: also ?? const [],
    );

    test('text keeps 4.5:1, non-text 3:1 on every stop (${brightness.name})', () {
      for (final stop in stops(also: [scheme.primary])) {
        final blend = Color.alphaBlend(stop, base);
        expect(_contrast(scheme.primary, blend), greaterThanOrEqualTo(3.0));
        expect(_contrast(scheme.onSurface, blend), greaterThanOrEqualTo(4.5));
        expect(
          _contrast(scheme.onSurfaceVariant, blend),
          greaterThanOrEqualTo(4.5),
        );
      }
    });

    test(
      'a non-text colour never makes a stop stronger (${brightness.name})',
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

  const blinding = [
    Color(0xFF0A0A06),
    Color(0xFF5A492A),
    Color(0xFF49120A),
    Color(0xFF6C6646),
  ];

  List<double> blAlphas(Brightness b) {
    final scheme = buildKanaruTheme(brightness: b).colorScheme;
    return [
      for (final c in readableGradientStops(
        blinding,
        base: scheme.surfaceContainerHigh,
        onSurface: scheme.onSurface,
        onSurfaceVariant: scheme.onSurfaceVariant,
        brightness: b,
        nonText: [scheme.primary],
      ))
        double.parse(c.a.toStringAsFixed(2)),
    ];
  }

  test('a dark cover keeps a visible tint with primary as non-text (light)', () {
    expect(blAlphas(Brightness.light), [0.20, 0.30, 0.25, 0.35]);
  });

  test('dark theme is not clamped (all stops at the start alpha)', () {
    expect(blAlphas(Brightness.dark), [0.45, 0.45, 0.45, 0.45]);
  });
}
