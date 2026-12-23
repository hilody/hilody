import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/text/text_sanitizer.dart';

void main() {
  test('removes controls, bidi and zero-width characters', () {
    const dirty =
        'a\u0000b\u0007c\u202Ed\u2066e\u200Bf\u200Dg\uFEFFh\u0085i\u007Fj';
    expect(sanitizeText(dirty), 'abcdefgh ij');
  });

  test('line breaks become one space, or one LF when kept', () {
    const text = 'a\r\nb\rc\nd\u2028e\tf';
    expect(sanitizeText(text), 'a b c d e f');
    expect(sanitizeText(text, keepLineBreaks: true), 'a\nb\nc\nd\ne\tf');
  });

  test('keeps text in other scripts and emoji', () {
    const text = 'Đừng làm trái tim anh đau 🎵 こんにちは';
    expect(sanitizeText(text), text);
  });

  test('a lone surrogate becomes the replacement character', () {
    final lone = String.fromCharCodes([0x61, 0xD83C, 0x62]);
    expect(sanitizeText(lone), 'a�b');
  });

  String cp(List<int> codes) => String.fromCharCodes(codes);
  final tags = cp([0xE0001, 0xE0069, 0xE0067, 0xE007F, 0xE0000]);
  final hidden = <(String, String, String)>[
    ('a tag run', 'a${tags}b', 'ab'),
    (
      'extra selectors after one letter',
      '漢${cp([0xFE00, 0xFE0F, 0xE0100, 0xE01EF])}b',
      '漢${cp([0xFE00])}b',
    ),
    (
      'a selector after an ASCII letter or a marker sign',
      'a\uFE0Fz\uFE00<\uFE0F/\uFE0F-\uFE0F>\uFE0F',
      'az</->',
    ),
    (
      'selectors with no base',
      cp([0xFE0F, 0x61, 0x20, 0xFE0F, 0x0A, 0xE0100, 0x65, 0x301, 0xFE0F]),
      'a \ne${cp([0x301])}',
    ),
    (
      'a selector after a tab or a break that follows a letter',
      '漢\t\uFE0F漢\n\uFE0F漢\r\uFE0F',
      '漢\t漢\n漢\n',
    ),
    (
      'the tags of a flag sequence',
      cp([0x1F3F4, 0xE0067, 0xE0062, 0xE0065, 0xE007F]),
      cp([0x1F3F4]),
    ),
    (
      'other invisible characters',
      'a${cp([0x34F, 0x2065, 0x206A, 0x206F, 0x115F, 0x1160, 0x3164, 0xFFA0])}b',
      'ab',
    ),
    (
      'the other ignorable ranges',
      'a${cp([0x17B4, 0x17B5, 0xFFF0, 0xFFF8, 0x1BCA0, 0x1BCA3, 0x1D173])}'
          '${cp([0x1D17A, 0xE0080, 0xE00FF, 0xE01F0, 0xE0FFF])}b',
      'ab',
    ),
    (
      'extra Mongolian selectors after one letter',
      '\u1820${cp([0x180B, 0x180C, 0x180D, 0x180F])}b ${cp([0x180F])}',
      '\u1820${cp([0x180B])}b ',
    ),
  ];
  for (final (name, input, expected) in hidden) {
    test('drops $name', () {
      expect(sanitizeText(input, keepLineBreaks: true), expected);
    });
  }

  test('keeps a variation selector after its base', () {
    final kept = cp([
      0x2764, 0xFE0F, // emoji + VS16
      0x1F3F3, 0xFE0F, // supplementary base
      0x845B, 0xE0100, // CJK + IVS
      0x31, 0xFE0F, 0x20E3, // keycap
    ]);
    expect(sanitizeText(kept), kept);
    final outside = cp([0x2800, 0x13430, 0x1820, 0x180F]);
    expect(sanitizeText(outside), outside);
  });

  test('clipRunes never splits a surrogate pair', () {
    expect(clipRunes('a🎵b', 2), 'a🎵');
    expect(clipRunes('abc', 5), 'abc');
    expect(clipRunes('abc', 0), '');
  });
}
