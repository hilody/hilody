import 'package:flutter_test/flutter_test.dart';
import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  double contrast(Color a, Color b) {
    final x = a.computeLuminance();
    final y = b.computeLuminance();
    final hi = x > y ? x : y;
    final lo = x > y ? y : x;
    return (hi + .05) / (lo + .05);
  }

  test('fill is white 5 % on dark and black 4.5 % on light', () {
    expect(
      KRowColors.fill(Brightness.dark),
      Colors.white.withValues(alpha: 0.05),
    );
    expect(
      KRowColors.fill(Brightness.light),
      Colors.black.withValues(alpha: 0.045),
    );
  });

  test('playing titles on row and grid fills follow the cover seed at 4.5:1', () {
    for (final brightness in Brightness.values) {
      for (final seed in const [
        hilodySeed, Color(0xFFD9822B), Color(0xFF3A7BD5),
        // Representative cover colours, including muted and saturated extremes.
        Color(0xFF8A8580),
        Color(0xFF0F2A5C),
        Color(0xFFF2C14E),
        Color(0xFF00FF00),
      ]) {
        final scheme = buildHilodyTheme(
          brightness: brightness,
          seed: seed,
        ).colorScheme;
        final colors = KRowColors.mediaInk(
          scheme,
          brightness,
          current: true,
          selected: false,
          dimmed: false,
        );
        expect(colors.title, scheme.primary);
        for (final base in [scheme.surface, scheme.surfaceContainerLow]) {
          for (final fill in [
            KRowColors.fill(brightness),
            scheme.onSurface.withValues(alpha: 0.06),
          ]) {
            expect(
              contrast(colors.title, Color.alphaBlend(fill, base)),
              greaterThanOrEqualTo(4.5),
              reason: '$brightness $seed on $base with $fill',
            );
          }
        }
      }
    }
  });

  test('secondary text on a selected row is 85 %', () {
    expect(KRowColors.containerSoftAlpha, 0.85);
  });

  group('selected fill', () {
    test('light uses the fixed secondary pair', () {
      final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF3366CC));
      expect(
        KRowColors.selected(scheme, Brightness.light),
        scheme.secondaryFixedDim,
      );
      expect(
        KRowColors.onSelected(scheme, Brightness.light),
        scheme.onSecondaryFixed,
      );
    });

    test('dark is secondary at tone 40 with white text, for any seed', () {
      for (final seed in const [
        Color(0xFF3366CC),
        Color(0xFFCC3355),
        Color(0xFF88AA22),
      ]) {
        final scheme = ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        );
        final fill = KRowColors.selected(scheme, Brightness.dark);
        expect(Hct.fromInt(fill.toARGB32()).tone, closeTo(40, 1));
        expect(KRowColors.onSelected(scheme, Brightness.dark), Colors.white);
        // White on tone 40 is at least 4.5:1.
        expect(
          (1.05) / (fill.computeLuminance() + 0.05),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
  });

  test('disabled title and subtitle meet their separate contrast floors', () {
    for (final brightness in Brightness.values) {
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF3366CC),
        brightness: brightness,
      );
      for (final (surface, selected) in [
        (scheme.surfaceContainerLow, false),
        (scheme.surfaceContainerHigh, false),
        (scheme.surfaceContainerLowest, false),
        (KRowColors.selected(scheme, brightness), true),
      ]) {
        final title = contrast(
          KRowColors.disabledTitle(scheme, brightness, selected: selected),
          surface,
        );
        final subtitle = contrast(
          KRowColors.disabledSubtitle(scheme, brightness, selected: selected),
          surface,
        );
        expect(title, greaterThanOrEqualTo(4.5));
        expect(subtitle, greaterThanOrEqualTo(3));
        expect(title / subtitle, greaterThanOrEqualTo(1.25));
      }
    }
  });
}
