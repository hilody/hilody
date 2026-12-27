import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec_read.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/package/skin_contrast.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

(LyricsList, List<String>) _read(Map<String, Object?> block) {
  final warnings = <SkinWarning>[];
  final spec = readLyricsSpec(
    {'kind': 'list', 'reveal': 'type', ...block},
    kinds: {LyricsSkinKind.list},
    onWarning: warnings.add,
  )!;
  return (spec.list!, [for (final w in warnings) w.path]);
}

/// Every ground the words stand on, patterns included: guides run beside them.
List<int> _grounds(LyricsList code, LyricsListColours colours) => [
  ...colours.background,
  ?colours.line,
  if (code.texture case final texture? when texture != CodeTexture.guides)
    if (colours.pattern case final pattern?)
      for (final ground in colours.background)
        skinBlend(pattern, codeTextureDensity(texture), ground),
];

void _readable(LyricsList code) {
  final colours = code.light!;
  expect(
    lowestContrast(colours.text, _grounds(code, colours)),
    greaterThanOrEqualTo(4.5),
  );
}

void main() {
  test('yellow words on a white ground turn black', () {
    final (code, warned) = _read({
      'colors': {'background': '#ffffff', 'text': '#ffee00'},
    });
    expect(code.light!.text, 0x000000);
    expect(warned, ['lyrics.colors.text']);
    _readable(code);
  });

  test('grounds too light and too dark at once: the first one stays', () {
    final (code, warned) = _read({
      'colors': {
        'background': ['#ffffff', '#000000', '#777777'],
        'text': '#000000',
      },
    });
    expect(code.light!.background, [0xffffff]);
    expect(code.light!.text, 0x000000);
    expect(warned, ['lyrics.colors.background']);
  });

  test('a bad stop of three is left out', () {
    final (code, warned) = _read({
      'colors': {
        'background': ['#101010', 'primary', '#202020'],
      },
    });
    expect(code.light!.background, [0x101010, 0x202020]);
    expect(warned, ['lyrics.colors.background']);
    _readable(code);
  });

  test('a line that breaks every colour of the words is dropped', () {
    final (code, warned) = _read({
      'colors': {'background': '#000000', 'text': '#ffffff', 'line': '#ffffff'},
    });
    expect(code.light!.line, isNull);
    expect(code.light!.text, 0xffffff);
    expect(warned, ['lyrics.colors.line']);
    _readable(code);
  });

  test('a theme role is refused where the contrast has to be known', () {
    for (final key in ['text', 'line', 'pattern']) {
      final (_, warned) = _read({
        'colors': {'background': '#000000', key: 'onSurface'},
      });
      expect(warned, ['lyrics.colors.$key'], reason: key);
    }
    final (code, warned) = _read({
      'colors': {'background': 'onSurface'},
    });
    expect(code.light, isNull);
    expect(warned, ['lyrics.colors.background']);
  });

  test('side colours under their floor are the words; roles stay', () {
    final (code, warned) = _read({
      'colors': {
        'background': '#101010',
        'text': '#f0f0f0',
        // 3.5 to 1: enough for a name, not for a comment.
        'function': '#6a6a6a',
        'comment': '#6a6a6a',
        'code': '#222222',
        'artist': 'primary',
      },
    });
    expect(code.light!.function, isA<SkinRgbColor>());
    expect(code.light!.comment, isNull);
    expect(code.light!.code, isNull);
    expect(code.light!.artist, isA<SkinRoleColor>());
    expect(warned, ['lyrics.colors.code', 'lyrics.colors.comment']);
  });

  test('dark lies over the colours and is held to the same rules', () {
    final (code, warned) = _read({
      'colors': {
        'background': '#ffffff',
        'text': '#000000',
        'function': '#0a5fc0',
      },
      'dark': {
        'colors': {'background': '#101010'},
      },
    });
    expect(code.light!.text, 0x000000);
    expect(code.dark!.text, 0xffffff);
    expect(code.dark!.function, isNotNull);
    expect(warned, ['lyrics.dark.colors.text']);
  });

  test('whatever the colours, the words read', () {
    final random = Random(7);
    String hex() =>
        '#${random.nextInt(1 << 24).toRadixString(16).padLeft(6, '0')}';
    for (var i = 0; i < 500; i++) {
      final (code, _) = _read({
        'activeLine': CodeActiveLine.values[i % 4].name,
        'texture': CodeTexture.values[i % 5].name,
        'colors': {
          'background': [hex(), if (i.isEven) hex()],
          'text': hex(),
          'line': hex(),
          'pattern': hex(),
        },
      });
      _readable(code);
    }
  });

  test('the readers and hilody_ui measure the same contrast', () {
    final random = Random(1);
    for (var i = 0; i < 1000; i++) {
      final a = random.nextInt(1 << 24), b = random.nextInt(1 << 24);
      expect(
        skinContrast(a, b),
        closeTo(
          contrastRatio(Color(0xFF000000 | a), Color(0xFF000000 | b)),
          0.01,
        ),
        reason: '$a $b',
      );
    }
  });
}
