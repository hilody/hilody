import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec_read.dart';
import 'package:hilody/src/plugins/domain/package/package_problem.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/package/skin_contrast.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';
import 'package:hilody/src/plugins/domain/skins/lyrics_skin_part.dart';

const _all = {LyricsSkinKind.chat, LyricsSkinKind.route, LyricsSkinKind.list};

/// A scene skin, [over] laid over the block and [scene] over its `scene`.
Map<String, Object?> _scene([
  Map<String, Object?> over = const {},
  Map<String, Object?> scene = const {},
]) => {
  'kind': 'list',
  'scene': {
    'rest': 'assets/rest.webp',
    'played': 'assets/played.webp',
    'tileHeight': 360,
    ...scene,
  },
  ...over,
};

/// A scene skin without [key] in its `scene`.
Map<String, Object?> _without(String key) {
  final block = _scene();
  (block['scene']! as Map).remove(key);
  return block;
}

(LyricsSpec?, List<String>) _read(Object? block) {
  final warnings = <SkinWarning>[];
  final spec = readLyricsSpec(block, kinds: _all, onWarning: warnings.add);
  return (spec, [for (final w in warnings) w.path]);
}

/// The path of the problem that makes [block] unreadable.
String _broken(Object? block) {
  try {
    _read(block);
  } on PackageProblemError catch (e) {
    return e.problem.detail;
  }
  fail('accepted unexpectedly');
}

(LyricsDialog, List<String>) _dialog(Map<String, Object?> over) {
  final warnings = <SkinWarning>[];
  final spec = readLyricsSpec(
    {'kind': 'dialog', ...over},
    kinds: const {LyricsSkinKind.dialog},
    onWarning: warnings.add,
  )!;
  return (spec.dialog!, [for (final w in warnings) w.path]);
}

/// The header of a PNG of [width] by [height], enough for the checks.
Uint8List _png(int width, int height) => Uint8List.fromList([
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
  0,
  0,
  0,
  13,
  ...'IHDR'.codeUnits,
  for (final side in [width, height])
    for (var shift = 24; shift >= 0; shift -= 8) (side >> shift) & 0xFF,
  8,
  6,
  0,
  0,
  0,
]);

String? _refused(Map<String, Object?> over, Map<String, Uint8List> assets) {
  final (dialog, _) = _dialog(over);
  const part = LyricsSkinPart(kinds: {LyricsSkinKind.dialog});
  try {
    part.checkAssets(
      LyricsSpec(kind: LyricsSkinKind.dialog, dialog: dialog),
      assets,
    );
  } on PackageProblemError catch (e) {
    return (e.problem as InvalidAsset).reason;
  }
  return null;
}

Map<String, Object?> _frame(int slice, [String edge = 'stretch']) => {
  'image': 'assets/frame.png',
  'slice': slice,
  'edge': edge,
};

/// The four sample skins of the mockup.
const _dialogSkins = <String, Map<String, Object?>>{
  'pixel': {
    'font': 'vt323',
    'colors': {
      'background': '#1b2250',
      'text': '#ffffff',
      'primary': '#ffd23f',
      'secondary': '#7ce0c3',
    },
    'frame': {'image': 'assets/frame.png', 'slice': 18, 'edge': 'stretch'},
    'mark': {'image': 'assets/mark.png'},
    'portrait': {'place': 'inside', 'shape': 'square', 'cells': 16},
    'scene': [
      {'image': 'assets/town.png'},
      {'image': 'assets/clouds.png', 'drift': 5},
    ],
  },
  'anime': {
    'colors': {
      'background': '#ffffff',
      'text': '#2c2350',
      'primary': '#c23a70',
      'secondary': '#2f6fd0',
    },
    'frame': {'image': 'assets/frame.webp', 'slice': 24, 'inset': 2},
    'mark': {'image': 'assets/petal.webp', 'spin': true},
    'portrait': {'place': 'stand', 'shape': 'soft', 'cells': 0},
    'scene': [
      {'image': 'assets/sky.webp'},
      {'image': 'assets/clouds.webp', 'drift': 3},
    ],
    'dark': {
      'colors': {
        'background': '#1d1b3a',
        'text': '#f3eeff',
        'primary': '#ff9cc4',
        'secondary': '#9cc7ff',
      },
      'frame': {'image': 'assets/frame-dark.webp'},
      'scene': [
        {'image': 'assets/night.webp'},
        {'image': 'assets/clouds-dark.webp'},
      ],
    },
  },
  'scroll': {
    'font': 'alegreya',
    'colors': {
      'background': '#efdcb0',
      'text': '#3a2412',
      'primary': '#8c2f22',
      'secondary': '#2f5a4a',
    },
    'frame': {'image': 'assets/frame.webp', 'slice': 30, 'edge': 'repeat'},
    'mark': {
      'image': 'assets/point.webp',
      'bob': [3, 1.8],
    },
    'portrait': {
      'place': 'above',
      'shape': 'round',
      'cells': 0,
      'duotone': ['#3a2412', '#f0dcae'],
    },
    'scene': [
      {'image': 'assets/map.webp'},
    ],
    'dark': {
      'colors': {
        'background': '#3b2a19',
        'text': '#f3e2bb',
        'primary': '#e0a35a',
        'secondary': '#8fc0a4',
      },
      'frame': {'image': 'assets/frame-dark.webp'},
      'scene': [
        {'image': 'assets/map-dark.webp'},
      ],
    },
  },
  'puppet': {
    'font': 'itim',
    'colors': {
      'background': '#21130b',
      'text': '#ffe9c4',
      'primary': '#f2b13c',
      'secondary': '#e8694a',
    },
    'frame': {'image': 'assets/frame.webp', 'slice': 28},
    'mark': {'image': 'assets/flame.webp'},
    'portrait': {
      'place': 'above',
      'shape': 'arch',
      'cells': 0,
      'duotone': ['#1a0d06', '#ffc766'],
      'hard': true,
    },
    'scene': [
      {'image': 'assets/stage.webp'},
      {'image': 'assets/boat.webp', 'drift': 4},
    ],
  },
};

void main() {
  test('defaults: app font, app colours, no scene', () {
    final (spec, warned) = _read({'kind': 'chat'});
    expect(spec!.kind, LyricsSkinKind.chat);
    expect(spec.font, LyricsSkinFont.sans);
    expect(spec.primary, isNull);
    expect(spec.secondary, isNull);
    expect(spec.scene, isNull);
    expect(warned, isEmpty);
  });

  test('every key of a scene skin is read', () {
    final (spec, warned) = _read(
      _scene(
        {
          'font': 'mono',
          'align': 'center',
          'reveal': 'sweep',
          'colors': {'primary': '#102030'},
        },
        {'restTint': '#405060'},
      ),
    );
    expect(spec!.kind, LyricsSkinKind.list);
    expect(spec.font, LyricsSkinFont.mono);
    expect(spec.align, LyricsSkinAlign.center);
    expect((spec.primary! as SkinRgbColor).rgb, 0x102030);
    expect(spec.darkPrimary, isNull);
    expect(spec.list, isNull);
    expect(spec.scene!.rest, 'assets/rest.webp');
    expect(spec.scene!.played, 'assets/played.webp');
    expect(spec.scene!.tileHeight, 360);
    expect((spec.scene!.restTint! as SkinRgbColor).rgb, 0x405060);
    expect(warned, isEmpty);
  });

  test('a scene draws no bouncing words and no ball', () {
    final (spec, warned) = _read(_scene({'reveal': 'bounce', 'ball': 'dot'}));
    expect(spec!.scene, isNotNull);
    expect(spec.list, isNull);
    expect(warned, unorderedEquals(['lyrics.reveal', 'lyrics.ball']));
  });

  test('tileHeight keeps 240 to 480 and clamps outside it', () {
    for (final (raw, kept, warns) in [
      (240, 240.0, false),
      (480, 480.0, false),
      (239, 240.0, true),
      (481, 480.0, true),
    ]) {
      final (spec, warned) = _read(_scene({}, {'tileHeight': raw}));
      expect(spec!.scene!.tileHeight, kept, reason: '$raw');
      expect(
        warned,
        warns ? ['lyrics.scene.tileHeight'] : isEmpty,
        reason: '$raw',
      );
    }
  });

  test('a wrong optional value gives its default and names its path', () {
    for (final (block, path) in <(Map<String, Object?>, String)>[
      (_scene({'font': 'comic'}), 'lyrics.font'),
      (_scene({'font': 3}), 'lyrics.font'),
      (_scene({'align': 'justify'}), 'lyrics.align'),
      (_scene({'colors': 'red'}), 'lyrics.colors'),
      (
        _scene({
          'colors': {'primary': 'red'},
        }),
        'lyrics.colors.primary',
      ),
      (_scene({}, {'restTint': 'x'}), 'lyrics.scene.restTint'),
    ]) {
      final (spec, warned) = _read(block);
      expect(spec!.font, LyricsSkinFont.sans, reason: '$block');
      expect(spec.align, isNull, reason: '$block');
      expect(spec.primary, isNull, reason: '$block');
      expect(spec.scene!.restTint, isNull, reason: '$block');
      expect(warned, [path], reason: '$block');
    }
  });

  test('the old kinds are not read', () {
    for (final kind in ['scene', 'code']) {
      expect(
        readLyricsSpec({'kind': kind}, kinds: LyricsSkinKind.values.toSet()),
        isNull,
        reason: kind,
      );
    }
  });

  test('a scene goes with no key of the rows it does not draw', () {
    final (spec, warned) = _read(
      _scene({
        'reveal': 'type',
        'statement': '{text}',
        'numbers': true,
        'activeLine': 'band',
        'colors': {'primary': '#102030', 'background': '#000000'},
        'dark': {
          'colors': {'text': '#ffffff'},
        },
      }),
    );
    expect(spec!.list, isNull);
    expect(spec.scene, isNotNull);
    expect(spec.primary, isNotNull);
    expect(
      warned,
      unorderedEquals([
        'lyrics.reveal',
        'lyrics.statement',
        'lyrics.numbers',
        'lyrics.activeLine',
        'lyrics.colors.background',
        'lyrics.dark.colors.text',
      ]),
    );
  });

  test('a required key missing or wrong breaks the block', () {
    expect(_broken('chat'), 'lyrics');
    expect(_broken(<String, Object?>{}), 'lyrics.kind');
    expect(_broken({'kind': 1}), 'lyrics.kind');
    for (final key in ['rest', 'played', 'tileHeight']) {
      expect(_broken(_without(key)), 'lyrics.scene.$key');
      expect(_broken(_scene({}, {key: true})), 'lyrics.scene.$key');
    }
    expect(_broken(_scene({}, {'rest': '../rest.png'})), 'lyrics.scene.rest');
    expect(
      _broken(_scene({}, {'played': 'assets/p.gif'})),
      'lyrics.scene.played',
    );
    expect(_broken({'kind': 'list', 'scene': 'hill'}), 'lyrics.scene');
  });

  test('a kind this build cannot draw is not read', () {
    expect(_read({'kind': 'dialog'}).$1, isNull);
    expect(
      readLyricsSpec({'kind': 'list'}, kinds: {LyricsSkinKind.chat}),
      isNull,
    );
    expect(readLyricsSpec('anything', kinds: const {}), isNull);
  });

  group('list', () {
    (LyricsSpec, List<SkinWarning>) listed(Map<String, Object?> block) {
      final warnings = <SkinWarning>[];
      final spec = readLyricsSpec(
        {'kind': 'list', ...block},
        kinds: {LyricsSkinKind.list},
        onWarning: warnings.add,
      )!;
      return (spec, warnings);
    }

    (LyricsList, List<String>) code(Map<String, Object?> block) {
      final (spec, warnings) = listed({'reveal': 'type', ...block});
      return (spec.list!, [for (final w in warnings) w.path]);
    }

    test('nothing said is the plain list', () {
      final (spec, warnings) = listed({});
      final read = spec.list!;
      expect(spec.scene, isNull);
      expect(spec.align, isNull);
      expect(read.reveal, LyricsReveal.sweep);
      expect(read.past, LyricsOtherLines.dim);
      expect(read.upcoming, LyricsOtherLines.dim);
      expect(read.activeLine, CodeActiveLine.fill);
      expect(warnings, isEmpty);
    });

    test('nothing said of typed words puts nothing around them', () {
      final (read, warned) = code({});
      expect(read.upcoming, LyricsOtherLines.hide);
      expect(read.statement, codeNoStatement);
      expect(read.comment, codeNoComment);
      expect(read.functions, isEmpty);
      expect(read.numbers, isFalse);
      expect(read.activeLine, CodeActiveLine.fill);
      expect(read.caret, CodeCaretShape.bar);
      expect(read.texture, isNull);
      expect(read.pictures, isEmpty);
      expect(read.light, isNull);
      expect(warned, isEmpty);
    });

    test('every key is read', () {
      final (read, warned) = code({
        'statement': r'$ {fn} "{text}"',
        'comment': '<!-- {text} -->',
        'functions': ['hát', 'echo2'],
        'numbers': false,
        'activeLine': 'fade',
        'past': 'hide',
        'upcoming': 'dim',
        'caret': {'image': 'assets/berry.png'},
        'texture': 'dots',
        'pictures': ['assets/cat.png', 'assets/cup.webp'],
        'glow': 6,
      });
      expect(read.statement, (
        head: r'$ {fn} ',
        open: '"',
        close: '"',
        tail: '',
      ));
      expect(read.comment, (before: '<!-- ', after: ' -->'));
      expect(read.functions, ['hát', 'echo2']);
      expect(read.numbers, isFalse);
      expect(read.activeLine, CodeActiveLine.fade);
      expect(read.past, LyricsOtherLines.hide);
      expect(read.upcoming, LyricsOtherLines.dim);
      expect(read.caretImage, 'assets/berry.png');
      expect(read.texture, CodeTexture.dots);
      expect(read.pictures, ['assets/cat.png', 'assets/cup.webp']);
      expect(read.glow, 6);
      expect(warned, isEmpty);
      final (wide, told) = code({'glow': 9});
      expect(wide.glow, codeGlowCap);
      expect(told, ['lyrics.glow']);
      expect(code({'caret': 'block'}).$1.caret, CodeCaretShape.block);
    });

    test('a template without quote marks keeps its head and tail whole', () {
      final (read, _) = code({'statement': '<{fn} c="{artist}">{text}</{fn}>'});
      expect(read.statement, (
        head: '<{fn} c="{artist}">',
        open: '',
        close: '',
        tail: '</{fn}>',
      ));
    });

    test('a statement outside its limits is the built-in one', () {
      for (final bad in <Object>[
        3,
        '{fn}()',
        '{text} {text}',
        '{x}({text})',
        '{ {text}',
        '{artist}{artist}({text})',
        '{fn}{fn}{fn}({text})',
        '${'a' * 33}{text}',
        '{text}${'a' * 43}',
        'قل({text})',
      ]) {
        final (read, warned) = code({'statement': bad});
        expect(read.statement, codeNoStatement, reason: '$bad');
        expect(warned, ['lyrics.statement'], reason: '$bad');
      }
      final (read, warned) = code({'statement': '{fn}\u202E({text})'});
      expect(read.statement.head, '{fn}(');
      expect(warned, isEmpty);
    });

    test('wrong values give their defaults, one warning each', () {
      final (read, warned) = code({
        'comment': '{text}${'-' * 17}',
        'functions': ['ok', 'no way', 'x' * 13, 4],
        'numbers': 'no',
        'activeLine': 'glow',
        'caret': {'image': 'assets/caret.json'},
        'texture': 'glow',
        'pictures': [for (var i = 0; i < 7; i++) 'assets/$i.png'],
      });
      expect(read.comment, codeNoComment);
      expect(read.functions, ['ok']);
      expect(read.numbers, isFalse);
      expect(read.activeLine, CodeActiveLine.fill);
      expect(read.caret, CodeCaretShape.bar);
      expect(read.caretImage, isNull);
      expect(read.texture, isNull);
      expect(read.pictures, hasLength(6));
      expect(
        warned,
        unorderedEquals([
          'lyrics.comment',
          'lyrics.functions',
          'lyrics.numbers',
          'lyrics.activeLine',
          'lyrics.caret',
          'lyrics.texture',
          'lyrics.pictures',
        ]),
      );
    });

    test('the five sample skins of the mockup read without a warning', () {
      for (final MapEntry(:key, :value) in _samples.entries) {
        final (read, warned) = code(value);
        expect(warned, isEmpty, reason: key);
        expect(read.light, isNotNull, reason: key);
      }
    });

    test('the middle between two stops is measured, not only the ends', () {
      // Black reads on both ends and not halfway between them.
      final (_, warned) = code({
        'colors': {
          'background': ['#ff0000', '#0080ff'],
          'text': '#000000',
        },
      });
      expect(warned, contains('lyrics.colors.background'));
    });

    test('an accent that hides on the ground is not kept', () {
      final (read, warned) = code({
        'colors': {'background': '#101010', 'primary': '#111111'},
      });
      expect(read.light!.primary, isNull);
      expect(warned, ['lyrics.colors.primary']);
    });

    test('a key that needs typed words is left out without them', () {
      for (final (block, path) in <(Map<String, Object?>, String)>[
        ({'statement': '{text};'}, 'lyrics.statement'),
        (
          {
            'functions': ['a'],
          },
          'lyrics.functions',
        ),
        ({'comment': '# {text}'}, 'lyrics.comment'),
        ({'numbers': true}, 'lyrics.numbers'),
        ({'caret': 'block'}, 'lyrics.caret'),
        (
          {
            'pictures': ['assets/a.png'],
          },
          'lyrics.pictures',
        ),
        ({'texture': 'ruled'}, 'lyrics.texture'),
        ({'texture': 'guides'}, 'lyrics.texture'),
        for (final key in ['artist', 'function', 'code'])
          (
            {
              'colors': {key: '#ffffff'},
            },
            'lyrics.colors.$key',
          ),
      ]) {
        final (spec, warnings) = listed(block);
        expect(
          [for (final w in warnings) (w.path, w.problem)],
          [(path, SkinWarningProblem.wrongCombination)],
          reason: '$block',
        );
        final read = spec.list!;
        expect(read.statement, codeNoStatement);
        expect(read.comment, codeNoComment);
        expect(read.functions, isEmpty);
        expect(read.numbers, isFalse);
        expect(read.caret, CodeCaretShape.bar);
        expect(read.pictures, isEmpty);
        expect(read.texture, isNull);
      }
    });

    test('the ball of bouncing words is a dot or a picture', () {
      for (final (block, image, path)
          in <(Map<String, Object?>, String?, String?)>[
            ({'reveal': 'bounce'}, null, null),
            ({'reveal': 'bounce', 'ball': 'dot'}, null, null),
            (
              {
                'reveal': 'bounce',
                'ball': {'image': 'assets/a.png'},
              },
              'assets/a.png',
              null,
            ),
            ({'reveal': 'bounce', 'ball': 'star'}, null, 'lyrics.ball'),
            ({'ball': 'dot'}, null, 'lyrics.ball'),
            (
              {
                'ball': {'image': 'assets/a.png'},
              },
              null,
              'lyrics.ball',
            ),
          ]) {
        final (spec, warnings) = listed(block);
        expect(spec.list!.ballImage, image, reason: '$block');
        expect(
          [for (final w in warnings) w.path],
          path == null ? isEmpty : [path],
          reason: '$block',
        );
      }
      expect(listed({'reveal': 'bounce'}).$1.list!.reveal, LyricsReveal.bounce);
      expect(
        listed({'ball': 'dot'}).$2.single.problem,
        SkinWarningProblem.wrongCombination,
      );
    });

    test('the primary of a bouncing skin also reads on the line colour', () {
      Map<String, Object?> block(String reveal) => {
        'reveal': reveal,
        'colors': {
          'background': '#000000',
          'text': '#ffffff',
          'line': '#505050',
          'primary': '#888888',
        },
      };
      expect(listed(block('sweep')).$2, isEmpty);
      final (spec, warnings) = listed(block('bounce'));
      expect([for (final w in warnings) w.path], ['lyrics.colors.primary']);
      expect(spec.list!.light!.primary, isNull);
    });

    test('a ground that names no colour is warned of as a wrong one is', () {
      for (final background in <Object?>[const <Object>[], null]) {
        final (spec, warnings) = listed({
          'colors': {'background': background, 'text': '#ffffff'},
        });
        expect(spec.list!.light, isNull, reason: '$background');
        expect(
          [for (final w in warnings) (w.path, w.problem)],
          [('lyrics.colors.background', SkinWarningProblem.invalidColor)],
          reason: '$background',
        );
      }
    });

    test('a ball picture is at most 96 pixels a side', () {
      final (spec, _) = listed({
        'reveal': 'bounce',
        'ball': {'image': 'assets/a.png'},
      });
      const part = LyricsSkinPart(kinds: {LyricsSkinKind.list});
      expect(part.assetsOf(spec), {'assets/a.png'});
      part.checkAssets(spec, {'a.png': _png(96, 96)});
      expect(
        () => part.checkAssets(spec, {'a.png': _png(97, 16)}),
        throwsA(
          isA<PackageProblemError>().having(
            (e) => '${e.problem}',
            'where and why',
            'InvalidAsset(assets/a.png, side, 97x16)',
          ),
        ),
      );
    });

    test('typed words start at the left', () {
      final (spec, warnings) = listed({'reveal': 'type', 'align': 'center'});
      expect(spec.align, LyricsSkinAlign.start);
      expect(
        [for (final w in warnings) (w.path, w.problem)],
        [('lyrics.align', SkinWarningProblem.wrongCombination)],
      );
      expect(listed({'align': 'center'}).$1.align, LyricsSkinAlign.center);
    });

    test('primary stands without a ground, the other colours do not', () {
      final (alone, none) = listed({
        'colors': {'primary': '#102030'},
        'dark': {
          'colors': {'primary': '#c0d0e0'},
        },
      });
      expect((alone.primary! as SkinRgbColor).rgb, 0x102030);
      expect((alone.darkPrimary! as SkinRgbColor).rgb, 0xc0d0e0);
      expect(alone.list!.light, isNull);
      expect(none, isEmpty);

      final (with0, told) = listed({
        'colors': {'primary': '#102030', 'text': '#ffffff'},
      });
      expect((with0.primary! as SkinRgbColor).rgb, 0x102030);
      expect(with0.list!.light, isNull);
      expect(
        [for (final w in told) (w.path, w.problem)],
        [('lyrics.colors.background', SkinWarningProblem.missing)],
      );
    });

    test('the line colour of a skin that marks nothing is under no words', () {
      final colours = {
        'background': '#000000',
        'text': '#ffffff',
        'line': '#eeeeee',
      };
      expect(listed({'colors': colours}).$2, isNotEmpty);
      final (spec, warnings) = listed({
        'activeLine': 'none',
        'colors': colours,
      });
      expect(warnings, isEmpty);
      expect(spec.list!.light!.text, 0xffffff);
      expect(spec.list!.light!.line, isNull);
    });

    test('the word being sung is read, a wrong key alone warned of', () {
      final (read, none) = listed({
        'activeWord': {
          'color': '#000000',
          'mark': 'pill',
          'markColor': 'primary',
        },
      });
      final word = read.list!.activeWord!;
      expect((word.color! as SkinRgbColor).rgb, 0);
      expect(word.mark, LyricsWordMark.pill);
      expect(word.markColor, isA<SkinRoleColor>());
      expect(none, isEmpty);

      for (final (value, path, kept) in [
        ('pill', 'lyrics.activeWord', false),
        ({'mark': 'wave'}, 'lyrics.activeWord.mark', true),
        ({'markColor': '#ffffff'}, 'lyrics.activeWord.markColor', true),
      ]) {
        final (spec, warnings) = listed({'activeWord': value});
        expect([for (final w in warnings) w.path], [path]);
        expect(spec.list!.activeWord != null, kept, reason: '$value');
        if (kept) {
          expect(spec.list!.activeWord!.mark, LyricsWordMark.none);
          expect(spec.list!.activeWord!.markColor, isNull);
        }
      }
    });

    test('a mark colour the word does not read on is warned of before the '
        'word\'s own', () {
      List<String> warned(String color, String markColor, [String? primary]) {
        final (_, warnings) = listed({
          'activeWord': {
            'color': color,
            'mark': 'pill',
            'markColor': markColor,
          },
          if (primary != null) 'colors': {'primary': primary},
        });
        return [for (final w in warnings) w.path];
      }

      expect(warned('#000000', '#111111', '#ffffff'), [
        'lyrics.activeWord.markColor',
      ]);
      expect(warned('#000000', '#111111', '#222222'), [
        'lyrics.activeWord.markColor',
        'lyrics.activeWord.color',
      ]);
      // The accent is the app's: only the mark's colour is known to fail.
      expect(warned('#000000', '#111111'), ['lyrics.activeWord.markColor']);
    });

    test('the word being sung reads on its pill sung or not, and gives up the '
        'mark colour first', () {
      ActiveWordColours pill(int? color, int? markColor) => activeWordColours(
        pill: true,
        underline: false,
        color: color,
        markColor: markColor,
        accent: 0xFFFFFF,
        words: 0x777777,
        grounds: const [0x000000],
        unsung: 0.65,
      );
      double reads(ActiveWordColours found) => skinContrast(
        skinBlend(found.ink!, found.unsung, found.fill!),
        found.fill!,
      );

      final kept = pill(0x000000, 0xFFD54A);
      expect((kept.ink, kept.fill), (0, 0xFFD54A));
      expect(reads(kept), greaterThanOrEqualTo(4.5));
      // Faint over a middle mark: raised until it reads.
      final raised = pill(0x000000, 0x999999);
      expect(raised.unsung, greaterThan(0.65));
      expect(reads(raised), greaterThanOrEqualTo(4.5));

      final unmarked = pill(0x000000, 0x111111);
      expect((unmarked.ink, unmarked.fill), (0, 0xFFFFFF));
      expect((unmarked.dropsMarkColor, unmarked.dropsColor), (true, false));

      final bare = pill(null, 0x808080);
      expect(bare.ink, anyOf(0x000000, 0xFFFFFF));
      expect(reads(bare), greaterThanOrEqualTo(4.5));
    });

    test('without a pill the word reads on the ground and its bar 3 to 1', () {
      final found = activeWordColours(
        pill: false,
        underline: true,
        color: 0x333333,
        markColor: 0x222222,
        accent: 0xFF4FB4,
        words: 0xFFFFFF,
        grounds: const [0x000000],
        unsung: 0.65,
      );
      expect((found.ink, found.fill), (null, 0xFF4FB4));
      expect((found.dropsColor, found.dropsMarkColor), (true, true));
    });

    test('dots over a stretch without words do not go with typed words', () {
      expect(listed({'gap': 'dots'}).$1.list!.gap, LyricsGap.dots);
      final (spec, warnings) = listed({'reveal': 'type', 'gap': 'dots'});
      expect(spec.list!.gap, LyricsGap.notes);
      expect(
        [for (final w in warnings) (w.path, w.problem)],
        [('lyrics.gap', SkinWarningProblem.wrongCombination)],
      );
    });

    test('dark colours laid flat are not read', () {
      final (read, warned) = code({
        'colors': {'background': '#ffffff'},
        'dark': {'background': '#000000'},
      });
      expect(read.dark, isNull);
      expect(warned, ['lyrics.dark.background']);
    });

    test('only a quote mark closes, so no character is cut in half', () {
      final (read, _) = code({'statement': '{fn} "{text}\u{1F600}'});
      expect(read.statement.close, '');
      expect(read.statement.tail, '\u{1F600}');
      final (broken, warned) = code({'statement': '{fn} {text}\uD800'});
      expect(broken.statement, codeNoStatement);
      expect(warned, ['lyrics.statement']);
    });

    test('a right to left name is not a function, and a brace cannot make a '
        'name across the words', () {
      final (read, warned) = code({
        'functions': ['قل', 'ok'],
        'statement': '{{text}artist}(',
      });
      expect(read.functions, ['ok']);
      expect(read.statement, codeNoStatement);
      expect(warned, unorderedEquals(['lyrics.functions', 'lyrics.statement']));
    });

    test('a wrong type says what was expected', () {
      final warnings = <SkinWarning>[];
      readLyricsSpec(
        {
          'kind': 'list',
          'reveal': 'type',
          'numbers': 'no',
          'colors': 'red',
          'dark': 3,
          'functions': 'sing',
          'pictures': 'a.png',
        },
        kinds: {LyricsSkinKind.list},
        onWarning: warnings.add,
      );
      expect(
        {for (final w in warnings) w.path: (w.problem, w.expectedType)},
        {
          'lyrics.numbers': (
            SkinWarningProblem.wrongType,
            SkinExpectedType.boolean,
          ),
          'lyrics.colors': (
            SkinWarningProblem.wrongType,
            SkinExpectedType.object,
          ),
          'lyrics.dark': (
            SkinWarningProblem.wrongType,
            SkinExpectedType.object,
          ),
          // No list type to name: not "must be text".
          'lyrics.functions': (SkinWarningProblem.unknownValue, null),
          'lyrics.pictures': (SkinWarningProblem.unknownValue, null),
        },
      );
    });
  });

  test('the sample dialog skins read without a warning', () {
    for (final MapEntry(key: name, value: block) in _dialogSkins.entries) {
      expect(_dialog(block).$2, isEmpty, reason: name);
    }
  });

  test('a dialog skin without keys is the built-in set', () {
    final (dialog, warned) = _dialog(const {});
    expect(warned, isEmpty);
    expect(dialog.light, isNull);
    expect(dialog.frame, isNull);
    expect(dialog.mark, isNull);
    expect(dialog.scene, isEmpty);
    expect(dialog.portrait, dialogDefaultPortrait);
  });

  test('corners are round unless a skin asks for square ones', () {
    expect(_dialog(const {}).$1.corners, DialogCorners.round);
    final (square, warned) = _dialog(const {'corners': 'square'});
    expect(square.corners, DialogCorners.square);
    expect(warned, isEmpty);
    final (wrong, named) = _dialog(const {'corners': 'bevel'});
    expect(wrong.corners, DialogCorners.round);
    expect(named, ['lyrics.corners']);
  });

  test('every dialog key is read', () {
    final (dialog, _) = _dialog(_dialogSkins['scroll']!);
    expect(dialog.light!.background, 0xefdcb0);
    expect(dialog.light!.text, 0x3a2412);
    expect((dialog.light!.primary! as SkinRgbColor).rgb, 0x8c2f22);
    expect(dialog.dark!.background, 0x3b2a19);
    expect(dialog.frame!.edge, DialogFrameEdge.repeat);
    expect(dialog.frame!.slice, 30);
    expect(dialog.frame!.darkImage, 'assets/frame-dark.webp');
    expect(dialog.mark!.bob, (amount: 3.0, seconds: 1.8));
    expect(dialog.portrait.shape, DialogShape.round);
    expect(dialog.portrait.duotone, (0x3a2412, 0xf0dcae));
    expect(dialog.scene.single.darkImage, 'assets/map-dark.webp');
    expect(dialog.images, hasLength(5));
  });

  test('a wrong dialog value gives the default and names its path', () {
    for (final (over, path) in <(Map<String, Object?>, String)>[
      ({'colors': 1}, 'lyrics.colors'),
      (
        {
          'colors': {'text': '#000000'},
        },
        'lyrics.colors.background',
      ),
      (
        {
          'colors': {'background': 'red'},
        },
        'lyrics.colors.background',
      ),
      ({'frame': 'x'}, 'lyrics.frame'),
      ({'frame': <String, Object?>{}}, 'lyrics.frame.image'),
      ({'frame': _frame(99)}, 'lyrics.frame.slice'),
      ({'frame': _frame(18, 'mirror')}, 'lyrics.frame.edge'),
      (
        {
          'mark': {'image': '../x.png'},
        },
        'lyrics.mark.image',
      ),
      (
        {
          'portrait': {'image': 'assets/me.png'},
        },
        'lyrics.portrait.image',
      ),
      (
        {
          'portrait': {'place': 'left'},
        },
        'lyrics.portrait.place',
      ),
      (
        {
          'portrait': {'cells': 3},
        },
        'lyrics.portrait.cells',
      ),
      (
        {
          'portrait': {'cells': 99},
        },
        'lyrics.portrait.cells',
      ),
      (
        {
          'portrait': {
            'duotone': ['#000000'],
          },
        },
        'lyrics.portrait.duotone',
      ),
      (
        {
          'portrait': {'hard': 1},
        },
        'lyrics.portrait.hard',
      ),
      ({'scene': 'x'}, 'lyrics.scene'),
    ]) {
      expect(_dialog(over).$2, [path], reason: '$over');
    }
  });

  test('a third scene layer is left out with one warning', () {
    final (dialog, warned) = _dialog({
      'scene': [
        for (final name in ['a', 'b', 'c'])
          {'image': 'assets/$name.png', 'drift': name == 'a' ? 20 : 0},
      ],
    });
    expect(dialog.scene.map((l) => l.image), ['assets/a.png', 'assets/b.png']);
    expect(dialog.scene.first.drift, 8);
    expect(warned, ['lyrics.scene', 'lyrics.scene.drift']);
  });

  test('dialog words and accents are held to their ground', () {
    final (dialog, warned) = _dialog({
      'colors': {
        'background': '#ffffff',
        'text': '#dddddd',
        'primary': '#eeeeee',
        'secondary': 'primary',
      },
    });
    expect(dialog.light!.text, 0x000000);
    expect(dialog.light!.primary, isNull);
    expect(dialog.light!.secondary, isA<SkinRoleColor>());
    expect(warned, ['lyrics.colors.text', 'lyrics.colors.primary']);
  });

  test('colours given for the dark theme alone are kept', () {
    final (dialog, warned) = _dialog({
      'dark': {
        'colors': {'background': '#102030'},
      },
    });
    expect(warned, isEmpty);
    expect(dialog.light, isNull);
    expect(dialog.dark!.background, 0x102030);
  });

  test('a dark part that would be skipped is told of', () {
    final (_, flat) = _dialog({
      'dark': {'background': '#102030'},
    });
    expect(flat, ['lyrics.dark.background']);
    final (_, frame) = _dialog({
      'dark': {
        'frame': {'image': 'assets/frame-dark.png'},
      },
    });
    expect(frame, ['lyrics.dark.frame']);
    final (_, layer) = _dialog({
      'scene': [
        {'image': 'assets/a.png'},
      ],
      'dark': {
        'scene': ['assets/a-dark.png'],
      },
    });
    expect(layer, ['lyrics.dark.scene']);
  });

  test('a turning mark, the fill inset and sharp dots are read', () {
    final (dialog, warned) = _dialog({
      'frame': {'image': 'assets/frame.png', 'inset': 4},
      'mark': {'image': 'assets/mark.png', 'spin': true},
      'scene': [
        {'image': 'assets/a.png', 'pixelated': true},
        {'image': 'assets/b.png'},
      ],
    });
    expect(warned, isEmpty);
    expect(dialog.frame!.inset, 4);
    expect(dialog.mark!.spin, isTrue);
    expect(dialog.scene.map((l) => l.pixelated), [true, false]);
  });

  test('words are held to the rows over a scene, not only to the box', () {
    // Reads 5.9 : 1 on the box, under 4.5 : 1 over a white scene.
    final (dialog, warned) = _dialog({
      'colors': {'background': '#102030', 'text': '#999999'},
    });
    expect(warned, ['lyrics.colors.text']);
    expect(dialog.light!.text, 0xffffff);
  });

  test('on a middle grey the words only have to read on the box', () {
    final (dialog, warned) = _dialog({
      'colors': {'background': '#747474', 'text': '#ffffff'},
    });
    expect(warned, isEmpty);
    expect(dialog.light!.text, 0xffffff);
  });

  test('the pictures of a dialog skin are held to their sizes', () {
    final frame = {'frame': _frame(18)};
    expect(_refused(frame, {'frame.png': _png(96, 96)}), isNull);
    // Both corners of a side must leave room for the edge between them.
    expect(_refused(frame, {'frame.png': _png(72, 72)}), 'slice');
    expect(_refused(frame, {'frame.png': _png(73, 73)}), isNull);
    final dark = {
      'scene': [
        {'image': 'assets/a.png'},
      ],
      'dark': {
        'scene': [
          {'image': 'assets/b.png'},
        ],
      },
    };
    expect(
      _refused(dark, {'a.png': _png(10, 10), 'b.png': _png(1441, 100)}),
      'side',
    );
    expect(_refused(frame, {'frame.png': _png(64, 64)}), 'slice');
    expect(_refused(frame, {'frame.png': _png(385, 96)}), 'side');
    final mark = {
      'mark': {'image': 'assets/mark.png'},
    };
    expect(_refused(mark, {'mark.png': _png(97, 16)}), 'side');
    final scene = {
      'scene': [
        {'image': 'assets/a.png'},
      ],
    };
    expect(_refused(scene, {'a.png': _png(1440, 1560)}), isNull);
    expect(_refused(scene, {'a.png': _png(1441, 100)}), 'side');
  });
}

Map<String, Object?> _colors(
  List<String> background,
  String text,
  String artist,
  String function,
  String code,
  String comment,
  String line,
  String primary,
  String pattern,
) => {
  'background': background,
  'text': text,
  'artist': artist,
  'function': function,
  'code': code,
  'comment': comment,
  'line': line,
  'primary': primary,
  'pattern': pattern,
};

/// The sample skins of `mockups/mobile/00-lyrics-code.html`.
final Map<String, Map<String, Object?>> _samples = {
  'neon': {
    'reveal': 'type',
    'font': 'jetbrainsMono',
    'statement': '{artist}.{fn}("{text}");',
    'comment': '// {text}',
    'functions': ['glow', 'drift', 'spark'],
    'activeLine': 'band',
    'texture': 'halo',
    'glow': 6,
    'colors': _colors(
      ['#1a0c2e', '#2b0f3f', '#120a24'],
      '#fff3fb',
      '#8fdcff',
      '#ff8ed2',
      '#a78cc6',
      '#c3b0e4',
      '#57206c',
      '#ff4fb4',
      '#7a2a86',
    ),
  },
  'term': {
    'reveal': 'type',
    'font': 'vt323',
    'statement': r'$ {fn} "{text}"',
    'comment': '# {text}',
    'numbers': false,
    'activeLine': 'fade',
    'caret': 'block',
    'texture': 'scanlines',
    'colors': _colors(
      ['#040a06'],
      '#c8ffd4',
      '#7ee29a',
      '#5fe08a',
      '#4fae6c',
      '#79c492',
      '#0f2a18',
      '#5fff97',
      '#0a1a0f',
    ),
  },
  'paper': {
    'reveal': 'type',
    'font': 'xanhMono',
    'statement': '{fn} “{text}”',
    'comment': '— {text}',
    'functions': ['hát', 'ngân', 'kể'],
    'activeLine': 'marker',
    'caret': 'underline',
    'texture': 'ruled',
    'colors': _colors(
      ['#fdf9ee'],
      '#1c2a63',
      '#8c3b2c',
      '#a13a2a',
      '#6d6a78',
      '#5a5f6b',
      '#ffe88a',
      '#d9574a',
      '#cfdceb',
    ),
    'dark': {
      'colors': _colors(
        ['#20242b'],
        '#f3ecd9',
        '#f0a58f',
        '#f2a08c',
        '#a3a0a8',
        '#b8b6b0',
        '#5a4c14',
        '#e8776a',
        '#323945',
      ),
    },
  },
  'web': {
    'reveal': 'type',
    'font': 'plexMono',
    'statement': '<{fn} class="{artist}">{text}</{fn}>',
    'comment': '<!-- {text} -->',
    'functions': ['p', 'em', 'li'],
    'texture': 'guides',
    'colors': _colors(
      ['#f6f9fd'],
      '#101a26',
      '#9a4708',
      '#0a5fc0',
      '#5a6878',
      '#466150',
      '#dceafc',
      '#0a6be0',
      '#c3d3e6',
    ),
    'dark': {
      'colors': _colors(
        ['#0e161f'],
        '#f3f8fd',
        '#f3b37c',
        '#76bdff',
        '#8b9cad',
        '#92b79c',
        '#17304a',
        '#4aa8ff',
        '#2b3f55',
      ),
    },
  },
  'cake': {
    'reveal': 'type',
    'font': 'mplusCode',
    'statement': '{fn}({artist}, "{text}")',
    'comment': '# {text}',
    'functions': ['hug', 'bake', 'sip'],
    'activeLine': 'fill',
    'caret': {'image': 'assets/berry.png'},
    'texture': 'dots',
    'colors': _colors(
      ['#fff4e4', '#ffe9e0'],
      '#4a1f16',
      '#a8326a',
      '#a84a12',
      '#94695a',
      '#7a5546',
      '#ffd0d8',
      '#e2486e',
      '#ffe0cc',
    ),
  },
};
