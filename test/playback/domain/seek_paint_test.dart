import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';

void main() {
  group('parseHexColor', () {
    const table = <String, int?>{
      '#1E88E5': 0xFF1E88E5,
      '1E88E5': 0xFF1E88E5,
      '#1e88e5': 0xFF1E88E5,
      ' #1e88e5 ': 0xFF1E88E5,
      '#000000': 0xFF000000,
      '#1E88E5FF': 0xFF1E88E5,
      '1e88e580': 0xFF1E88E5,
      '#FFF': null,
      '#1E88E': null,
      '#1E88E55': null,
      '#1E88E5555': null,
      '#GGGGGG': null,
      '##1E88E5': null,
      '#1E 88E5': null,
      '': null,
      '#': null,
    };
    for (final e in table.entries) {
      test('"${e.key}"', () => expect(parseHexColor(e.key), e.value));
    }
  });

  test('formatHexColor drops alpha and upper-cases', () {
    expect(formatHexColor(0x800a0b0c), '#0A0B0C');
    expect(formatHexColor(0xFF000001), '#000001');
  });

  test('defaults are solid with both boxes on the app', () {
    const d = SeekPaint.defaults;
    expect(d.mode, SeekPaintMode.solid);
    expect(d.a, const SeekBoxApp());
    expect(d.b, const SeekBoxApp());
    expect(d.isDefault, isTrue);
  });

  test('isDefault is false after any change, a hidden box B included', () {
    expect(const SeekPaint(mode: SeekPaintMode.gradient).isDefault, isFalse);
    expect(const SeekPaint(a: SeekBoxCustom(0x123456)).isDefault, isFalse);
    // Solid hides box B, yet the reset button must still show.
    expect(const SeekPaint(b: SeekBoxCustom(0x123456)).isDefault, isFalse);
  });

  test('a custom box is always opaque', () {
    expect(const SeekBoxCustom(0x00123456).argb, 0xFF123456);
    expect(const SeekBoxCustom(0x80ABCDEF).argb, 0xFFABCDEF);
  });

  test('value equality and hash', () {
    final color = 0x112233;
    final x = SeekPaint(a: SeekBoxCustom(color));
    const same = SeekPaint(a: SeekBoxCustom(0x112233));
    expect(identical(x, same), isFalse);
    expect(x, same);
    expect(x.hashCode, same.hashCode);
    expect(x, isNot(SeekPaint.defaults));
    expect(x, isNot(const SeekPaint(a: SeekBoxCustom(0x112234))));
    expect(const SeekBoxApp(), isNot(const SeekBoxCustom(0x000000)));
    final app = (SeekBoxApp.new)();
    expect(identical(app, const SeekBoxApp()), isFalse);
    expect(app, const SeekBoxApp());
    expect(app.hashCode, const SeekBoxApp().hashCode);
  });

  test('copyWith changes only what is named', () {
    const p = SeekPaint(
      mode: SeekPaintMode.gradient,
      a: SeekBoxCustom(0x112233),
      b: SeekBoxCustom(0x445566),
    );
    expect(p.copyWith(mode: SeekPaintMode.height).a, p.a);
    expect(p.copyWith(a: const SeekBoxApp()).b, p.b);
    expect(p.copyWith(b: const SeekBoxApp()).mode, p.mode);
  });

  group('the setting', () {
    const p = SeekPaint(
      mode: SeekPaintMode.height,
      a: SeekBoxCustom(0x0A0B0C),
      b: SeekBoxApp(),
    );

    test('key and default', () {
      expect(seekPaintSetting.key, 'playback.seek_bar_paint');
      expect(seekPaintSetting.defaultValue, SeekPaint.defaults);
    });

    test('encodes app and #RRGGBB', () {
      expect(seekPaintSetting.encode(p), {
        'mode': 'height',
        'a': '#0A0B0C',
        'b': 'app',
      });
    });

    test('decoding what it encoded gives an equal value', () {
      expect(seekPaintSetting.decode(seekPaintSetting.encode(p)), p);
    });

    test(
      'decoding the same JSON twice gives equal objects (no double notify)',
      () {
        final json = seekPaintSetting.encode(p);
        expect(seekPaintSetting.decode(json), seekPaintSetting.decode(json));
        expect(
          seekPaintSetting.decode(json).hashCode,
          seekPaintSetting.decode(json).hashCode,
        );
      },
    );

    test('a non-map throws so the setting default is used', () {
      expect(() => SeekPaint.fromJson('x'), throwsFormatException);
      expect(() => SeekPaint.fromJson(null), throwsFormatException);
    });
  });

  group('a bad or missing field takes its own default, others survive', () {
    const base = {'mode': 'height', 'a': '#112233', 'b': '#445566'};
    const custom = SeekPaint(
      mode: SeekPaintMode.height,
      a: SeekBoxCustom(0x112233),
      b: SeekBoxCustom(0x445566),
    );

    test('intact', () => expect(SeekPaint.fromJson(base), custom));

    void expectOnlyFieldFallsBack(SeekPaint o, String field) {
      const fallback = SeekPaint.defaults;
      expect(o.mode, field == 'mode' ? fallback.mode : custom.mode);
      expect(o.a, field == 'a' ? fallback.a : custom.a);
      expect(o.b, field == 'b' ? fallback.b : custom.b);
    }

    for (final field in base.keys) {
      for (final bad in <Object?>['nope', 7, null, '#12', true]) {
        test('$field = $bad', () {
          expectOnlyFieldFallsBack(
            SeekPaint.fromJson({...base, field: bad}),
            field,
          );
        });
      }
      test('$field missing', () {
        final m = {...base}..remove(field);
        expectOnlyFieldFallsBack(SeekPaint.fromJson(m), field);
      });
    }

    test('unprefixed, lower case and RRGGBBAA hex are accepted', () {
      expect(
        SeekPaint.fromJson({'a': 'abcdef'}).a,
        const SeekBoxCustom(0xABCDEF),
      );
      expect(
        SeekPaint.fromJson({'b': '#abcdef80'}).b,
        const SeekBoxCustom(0xABCDEF),
      );
    });

    test('the literal app is the app box', () {
      expect(SeekPaint.fromJson({'a': 'app'}).a, const SeekBoxApp());
    });

    test('keys of the retired colour setting are ignored', () {
      final p = SeekPaint.fromJson({
        'source': 'custom',
        'mode': 'gradient',
        'a': '#1E88E5',
        'b': '#8E24AA',
      });
      // Only the new fields count; `source` is inert.
      expect(p.mode, SeekPaintMode.gradient);
      expect(p.a, const SeekBoxCustom(0x1E88E5));
    });
  });
}
