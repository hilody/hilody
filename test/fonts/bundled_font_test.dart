import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/fonts/data/bundled_font_licenses.dart';
import 'package:hilody_ui/hilody_ui.dart';

/// Every character the font at [path] has a glyph for, read from its `cmap`
/// table (the Unicode subtables, formats 4 and 12).
Set<int> _characters(String path) {
  final data = ByteData.sublistView(File(path).readAsBytesSync());
  int u16(int at) => data.getUint16(at);
  int u32(int at) => data.getUint32(at);
  var cmap = 0;
  for (var i = 0; i < u16(4); i++) {
    if (u32(12 + 16 * i) == 0x636D6170) cmap = u32(12 + 16 * i + 8);
  }
  final found = <int>{};
  for (var i = 0; i < u16(cmap + 2); i++) {
    final table = cmap + u32(cmap + 4 + 8 * i + 4);
    if (u16(table) == 4) {
      final segments = u16(table + 6) ~/ 2;
      for (var s = 0; s < segments; s++) {
        final end = u16(table + 14 + 2 * s);
        final start = u16(table + 16 + 2 * segments + 2 * s);
        for (var c = start; c <= end && c < 0xFFFF; c++) {
          found.add(c);
        }
      }
    } else if (u16(table) == 12) {
      for (var g = 0; g < u32(table + 12); g++) {
        final group = table + 16 + 12 * g;
        for (var c = u32(group); c <= u32(group + 4); c++) {
          found.add(c);
        }
      }
    }
  }
  return found;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // A new font of the app is one more name here.
  const fonts = [
    'JetBrainsMono-Regular',
    'JetBrainsMono-Medium',
    'JetBrainsMono-Bold',
    'VT323-Regular',
    'XanhMono-Regular',
    'HilodySlabMono-Regular',
    'HilodySlabMono-Medium',
    'HilodySlabMono-Bold',
    'MPLUS1Code-Regular',
    'MPLUS1Code-Medium',
    'MPLUS1Code-Bold',
    'Alegreya-Regular',
    'Alegreya-SemiBold',
    'Itim-Regular',
  ];

  test('the bundled fonts hold every Vietnamese letter', () {
    const letters =
        'aàáảãạăằắẳẵặâầấẩẫậeèéẻẽẹêềếểễệiìíỉĩịoòóỏõọôồốổỗộơờớởỡợ'
        'uùúủũụưừứửữựyỳýỷỹỵđ';
    const marks = '“”‘’…–—₫';
    final wanted = '$letters${letters.toUpperCase()}$marks'.runes.toSet();
    // Signs a face was drawn without; the app's font stands in for them.
    final without = {'XanhMono-Regular': '₫'.runes.toSet()};
    for (final font in fonts) {
      expect(
        String.fromCharCodes(
          wanted
              .difference(_characters('assets/fonts/$font.ttf'))
              .difference(without[font] ?? const {}),
        ),
        isEmpty,
        reason: font,
      );
    }
  });

  test('the Telegram icon has its glyph in the font of hilody_ui', () {
    const icon = KIcons.telegram;
    expect(icon.fontPackage, 'hilody_ui');
    expect(icon.matchTextDirection, isFalse);
    expect(
      File('packages/hilody_ui/pubspec.yaml').readAsStringSync(),
      contains('- family: ${icon.fontFamily}\n'),
    );
    expect(
      _characters('packages/hilody_ui/fonts/PhosphorBrands.ttf'),
      contains(icon.codePoint),
    );
  });

  test('the licenses page names every bundled font', () async {
    registerBundledFontLicenses();
    final named = await LicenseRegistry.licenses
        .expand((entry) => entry.packages)
        .toSet();
    expect(
      named,
      containsAll([
        'Inter',
        'Nunito',
        'JetBrains Mono',
        'VT323',
        'Xanh Mono',
        'Hilody Slab Mono',
        'M PLUS 1 Code',
        'Alegreya',
        'Itim',
        'Phosphor Icons',
      ]),
    );
  });
}
