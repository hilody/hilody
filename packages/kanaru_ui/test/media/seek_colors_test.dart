import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;
import 'package:material_ui/material_ui.dart';

void main() {
  group('seekToneOf', () {
    const colors = [
      Color(0xFFE53935),
      Color(0xFF1E88E5),
      Color(0xFF43A047),
      Color(0xFFFDD835),
    ];

    test('keeps the hue and sets tone 40 on light, 80 on dark', () {
      for (final c in colors) {
        final src = Hct.fromInt(c.toARGB32());
        final light = Hct.fromInt(seekToneOf(c, Brightness.light).toARGB32());
        final dark = Hct.fromInt(seekToneOf(c, Brightness.dark).toARGB32());
        expect(light.tone, closeTo(40, 1));
        expect(dark.tone, closeTo(80, 1));
        for (final h in [light.hue, dark.hue]) {
          final diff = (h - src.hue).abs();
          expect(diff < 1.5 || diff > 358.5, isTrue, reason: '$c hue $h');
        }
      }
    });

    test('a grey stays grey', () {
      final hct = Hct.fromInt(
        seekToneOf(const Color(0xFF808080), Brightness.light).toARGB32(),
      );
      expect(hct.chroma, lessThan(3));
    });

    test('the same input gives the same colour, many inputs stay correct', () {
      expect(
        seekToneOf(colors.first, Brightness.dark),
        seekToneOf(colors.first, Brightness.dark),
      );
      // Past the memo size the oldest entries are evicted, results unchanged.
      final first = seekToneOf(const Color(0xFF010203), Brightness.light);
      for (var i = 0; i < 80; i++) {
        seekToneOf(Color(0xFF000000 | (i * 0x030507)), Brightness.light);
      }
      expect(seekToneOf(const Color(0xFF010203), Brightness.light), first);
    });
  });

  test('KSeekColors compares by value', () {
    const a = KSeekColors(a: Color(0xFF111111), b: Color(0xFF222222));
    expect(a, const KSeekColors(a: Color(0xFF111111), b: Color(0xFF222222)));
    expect(
      a.hashCode,
      const KSeekColors(a: Color(0xFF111111), b: Color(0xFF222222)).hashCode,
    );
    expect(
      a,
      isNot(const KSeekColors(a: Color(0xFF111111), b: Color(0xFF333333))),
    );
  });

  test('resolveSeekColors falls back to primary and tertiary', () {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.teal);
    expect(
      resolveSeekColors(null, scheme),
      KSeekColors(a: scheme.primary, b: scheme.tertiary),
    );
    const own = KSeekColors(a: Color(0xFF111111), b: Color(0xFF222222));
    expect(resolveSeekColors(own, scheme), own);
  });

  test('looks include colours in equality, default has none', () {
    const c = KSeekColors(a: Color(0xFF111111), b: Color(0xFF222222));
    expect(const KWaveLook().colors, isNull);
    expect(const KWaveLook(colors: c), isNot(const KWaveLook()));
    expect(const KWaveLook(colors: c), const KWaveLook(colors: c));
    expect(const KSquiggleLook().colors, isNull);
    expect(const KSquiggleLook().gradient, isFalse);
    expect(const KSquiggleLook(colors: c), isNot(const KSquiggleLook()));
    expect(const KSquiggleLook(gradient: true), isNot(const KSquiggleLook()));
    expect(const KFlatLook(colors: c), isNot(const KFlatLook()));
    expect(
      const KFlatLook(colors: c).hashCode,
      const KFlatLook(colors: c).hashCode,
    );
  });
}
