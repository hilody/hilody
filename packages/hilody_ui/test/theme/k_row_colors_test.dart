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

  test('playing gradient runs start to end over the theme containers', () {
    final scheme = buildHilodyTheme(brightness: Brightness.dark).colorScheme;
    final g = KRowColors.playingGradient(scheme);
    expect(g.colors, [
      scheme.primaryContainer,
      scheme.primaryContainer,
      scheme.tertiaryContainer,
    ]);
    expect(g.stops, [0, 0.25, 1]);
    expect(g.begin, AlignmentDirectional.centerStart);
    expect(g.end, AlignmentDirectional.centerEnd);
    // Mirrors with the cover in right-to-left.
    expect(g.begin.resolve(TextDirection.rtl), Alignment.centerRight);
    expect(g.begin.resolve(TextDirection.ltr), Alignment.centerLeft);
  });

  test('secondary text on a playing or selected row is 85 %', () {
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
