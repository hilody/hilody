import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/media/page_ground.dart';
import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;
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
    buildHilodyTheme(brightness: brightness).colorScheme;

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
      testWidgets('$name palette keeps primary or a readable stepped primary '
          '(${brightness.name})', (tester) async {
        final probe = _Probe();
        await tester.pumpWidget(
          _page(probe, palette: palette, brightness: brightness),
        );
        await tester.pumpAndSettle();
        final paint = KPageGround.maybeOf(
          tester.element(find.byType(KGroundAccent)),
        )!;
        final base = paint.base.withValues(alpha: 1);
        bool readsEverywhere(Color c) =>
            contrastRatio(c, base) >= 4.5 &&
            paint.stops.every(
              (stop) =>
                  contrastRatio(
                    c,
                    Color.alphaBlend(
                      stop.withValues(alpha: stop.a * paint.strength),
                      base,
                    ),
                  ) >=
                  4.5,
            );
        final accent = probe.accent!;
        expect(readsEverywhere(accent), isTrue);
        final hct = Hct.fromInt(scheme.primary.toARGB32());
        final tones = brightness == Brightness.light
            ? const [30.0, 20.0]
            : const [90.0];
        final candidates = [
          scheme.primary,
          for (final tone in tones)
            Color(Hct.from(hct.hue, hct.chroma, tone).toInt()),
        ];
        final expected = candidates.firstWhere(
          readsEverywhere,
          orElse: () => scheme.onSurface,
        );
        expect(accent, expected);
        if (!readsEverywhere(scheme.primary)) {
          expect(accent, isNot(scheme.onSurface));
          expect(Hct.fromInt(accent.toARGB32()).hue, closeTo(hct.hue, 1.0));
        }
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
  group('against the gradient stops', () {
    KPageGroundPaint paintOf(
      Color stop, {
      required double strength,
      bool drawn = true,
    }) => KPageGroundPaint(
      base: _scheme(Brightness.light).surface,
      stops: [stop],
      strength: strength,
      drawn: drawn,
    );

    Widget under(KPageGroundPaint paint, _Probe probe) => host(
      KPageGround(
        paint: paint,
        child: KGroundAccent(
          builder: (context, color) {
            probe.builds++;
            probe.accent = color;
            return const SizedBox();
          },
        ),
      ),
    );

    testWidgets('a stop that hides primary gives onSurface', (tester) async {
      final scheme = _scheme(Brightness.light);
      final probe = _Probe();
      await tester.pumpWidget(
        under(paintOf(scheme.primary, strength: 1), probe),
      );
      expect(probe.accent, scheme.onSurface);
    });

    testWidgets('steps primary through T30 then T20 before onSurface', (
      tester,
    ) async {
      final scheme = _scheme(Brightness.light);
      final hct = Hct.fromInt(scheme.primary.toARGB32());
      final t30 = Color(Hct.from(hct.hue, hct.chroma, 30).toInt());
      final t20 = Color(Hct.from(hct.hue, hct.chroma, 20).toInt());
      // T80 stop: primary (T40) < 4.5:1, T30 >= 4.5:1.
      final midLight = Color(Hct.from(0, 0, 80).toInt());
      // T68 stop: T30 < 4.5:1, T20 >= 4.5:1.
      final midDark = Color(Hct.from(0, 0, 68).toInt());
      final probe = _Probe();
      final paint = paintOf(midLight, strength: 1);
      await tester.pumpWidget(under(paint, probe));
      expect(probe.accent, t30);

      paint.update(
        base: paint.base,
        stops: [midDark],
        strength: 1,
        drawn: true,
      );
      await tester.pump();
      expect(probe.accent, t20);

      paint.update(
        base: paint.base,
        stops: [scheme.primary],
        strength: 1,
        drawn: true,
      );
      await tester.pump();
      expect(probe.accent, scheme.onSurface);
    });

    testWidgets('the same stop at strength 0 or not drawn keeps primary', (
      tester,
    ) async {
      final scheme = _scheme(Brightness.light);
      for (final paint in [
        paintOf(scheme.primary, strength: 0),
        paintOf(scheme.primary, strength: 1, drawn: false),
      ]) {
        final probe = _Probe();
        await tester.pumpWidget(under(paint, probe));
        expect(probe.accent, scheme.primary);
      }
    });

    testWidgets('primary that fades under 4.5 : 1 until it is sung is left', (
      tester,
    ) async {
      final scheme = _scheme(Brightness.light);
      final stop = Color(Hct.from(0, 0, 87).toInt());
      double ratio(double alpha) => contrastRatio(
        Color.alphaBlend(scheme.primary.withValues(alpha: alpha), stop),
        stop,
      );
      expect(ratio(1), greaterThanOrEqualTo(4.5));
      expect(ratio(.8), lessThan(4.5));
      final probe = _Probe();
      Widget page(double? unsung) => host(
        KPageGround(
          paint: paintOf(stop, strength: 1),
          child: KGroundAccent(
            unsung: unsung,
            builder: (context, color) {
              probe.accent = color;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpWidget(page(null));
      expect(probe.accent, scheme.primary);
      await tester.pumpWidget(page(.8));
      expect(probe.accent, isNot(scheme.primary));
      expect(
        contrastRatio(
          Color.alphaBlend(probe.accent!.withValues(alpha: .8), stop),
          stop,
        ),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('a flip during the tint rebuilds exactly once each way', (
      tester,
    ) async {
      final scheme = _scheme(Brightness.light);
      final paint = paintOf(scheme.primary, strength: 0);
      final probe = _Probe();
      await tester.pumpWidget(under(paint, probe));
      final first = probe.builds;
      void set(double strength) => paint.update(
        base: paint.base,
        stops: paint.stops,
        strength: strength,
        drawn: true,
      );
      // A small step that changes nothing, then the one that hides primary.
      set(0.05);
      await tester.pump();
      expect(probe.accent, scheme.primary);
      set(1);
      await tester.pump();
      expect(probe.accent, scheme.onSurface);
      expect(probe.builds - first, 1);
      set(0);
      await tester.pump();
      expect(probe.accent, scheme.primary);
      expect(probe.builds - first, 2);
    });
  });
}
