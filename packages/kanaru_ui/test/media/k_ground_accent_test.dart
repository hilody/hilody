import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const _red = [Color(0xFFB71C1C), Color(0xFFE53935)];
const _pale = [Color(0xFFFFF59D), Color(0xFFFFFFFF)];
const _nearBlack = [Color(0xFF050505), Color(0xFF101010)];

class _Probe {
  int builds = 0;
  Color? accent;
}

Widget _page(
  _Probe probe, {
  List<Color>? palette,
  Color? base,
  Brightness brightness = Brightness.light,
  bool withGround = true,
}) {
  final accent = KGroundAccent(
    builder: (context, color) {
      probe.builds++;
      probe.accent = color;
      return const SizedBox();
    },
  );
  return host(
    withGround
        ? CoverTintBackground(palette: palette, base: base, child: accent)
        : accent,
    brightness: brightness,
  );
}

ColorScheme _scheme(Brightness brightness) =>
    buildKanaruTheme(brightness: brightness).colorScheme;

void main() {
  for (final brightness in Brightness.values) {
    final scheme = _scheme(brightness);

    testWidgets('no ground: primary on the surface (${brightness.name})', (
      tester,
    ) async {
      final probe = _Probe();
      await tester.pumpWidget(
        _page(probe, withGround: false, brightness: brightness),
      );
      expect(probe.accent, scheme.primary);
    });

    testWidgets('a base that hides primary gives onSurface '
        '(${brightness.name})', (tester) async {
      final probe = _Probe();
      await tester.pumpWidget(
        _page(probe, base: scheme.primary, brightness: brightness),
      );
      expect(probe.accent, scheme.onSurface);
    });

    testWidgets('a base primary reads on keeps primary (${brightness.name})', (
      tester,
    ) async {
      final probe = _Probe();
      await tester.pumpWidget(
        _page(probe, base: scheme.surface, brightness: brightness),
      );
      expect(probe.accent, scheme.primary);
    });

    for (final (name, palette) in [
      ('saturated', _red),
      ('pale', _pale),
      ('near black', _nearBlack),
    ]) {
      testWidgets('$name palette settles on primary or onSurface '
          '(${brightness.name})', (tester) async {
        final probe = _Probe();
        await tester.pumpWidget(
          _page(probe, palette: palette, brightness: brightness),
        );
        await tester.pumpAndSettle();
        expect(probe.accent, anyOf(scheme.primary, scheme.onSurface));
        // Whatever it chose reads on the base the ground sits on.
        final base = scheme.surface;
        double lum(Color c) => c.computeLuminance();
        final chosen = probe.accent!;
        final ratio =
            (lum(chosen) > lum(base) ? lum(chosen) : lum(base)) + 0.05;
        final low = (lum(chosen) > lum(base) ? lum(base) : lum(chosen)) + 0.05;
        expect(ratio / low, greaterThanOrEqualTo(4.5));
      });
    }
  }

  testWidgets('a tint change rebuilds the builder at most once', (
    tester,
  ) async {
    final probe = _Probe();
    await tester.pumpWidget(_page(probe, palette: _pale));
    await tester.pumpAndSettle();
    final before = probe.builds;
    await tester.pumpWidget(_page(probe, palette: _red));
    final afterSwap = probe.builds;
    // Frames of the 300 ms tween.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    // One rebuild from the new widget itself, at most one from a flip.
    expect(probe.builds - afterSwap, lessThanOrEqualTo(1));
    expect(afterSwap - before, lessThanOrEqualTo(1));
  });

  testWidgets('a base change flips the answer without a new widget', (
    tester,
  ) async {
    final probe = _Probe();
    final scheme = _scheme(Brightness.light);
    await tester.pumpWidget(_page(probe, base: scheme.surface));
    expect(probe.accent, scheme.primary);
    await tester.pumpWidget(_page(probe, base: scheme.primary));
    expect(probe.accent, scheme.onSurface);
  });
}
