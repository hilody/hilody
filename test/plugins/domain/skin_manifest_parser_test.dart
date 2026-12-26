import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/package_problem.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/skins/skin_limits.dart';
import 'package:hilody/src/plugins/domain/skins/skin_manifest.dart';
import 'package:hilody/src/plugins/domain/skins/skin_manifest_parser.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';

import '../fixtures/lyrics_parts.dart';

Map<String, Object?> _validSkin([Map<String, Object?>? over]) => {
  'schema': 1,
  'id': 'neon',
  'version': 2,
  'name': 'Neon',
  'author': 'hilody',
  'license': 'CC0-1.0',
  'description': 'A bright neon seekbar.',
  'preview': {
    'seekbar': {
      'light': 'preview/seekbar-light.webp',
      'dark': 'preview/seekbar-dark.webp',
    },
  },
  'seekbar': {
    'track': {'kind': 'bars', 'density': 'mid'},
    'colors': {'primary': '#ff4fd8'},
    'glow': 8,
  },
  ...?over,
};

ParsedSkinManifest _ok(Map<String, Object?> json) =>
    switch (parseSkinManifest(jsonEncode(json))) {
      Ok(:final value) => value,
      Err(:final error) => fail('refused: $error'),
    };

PackageProblem _err(Map<String, Object?> json) =>
    switch (parseSkinManifest(jsonEncode(json))) {
      Ok() => fail('accepted unexpectedly'),
      Err(:final error) => error,
    };

void main() {
  test('parses a valid skin.json with zero warnings', () {
    final parsed = _ok(_validSkin());
    expect(parsed.warnings.isEmpty, isTrue);
    expect(parsed.warnings.items, isEmpty);
    final m = parsed.manifest;
    expect(m.schema, 1);
    expect(m.id, 'neon');
    expect(m.version, 2);
    expect(m.name, 'Neon');
    expect(m.author, 'hilody');
    expect(m.license, 'CC0-1.0');
    expect(m.description, 'A bright neon seekbar.');
    expect(m.seekbarPreview.light, 'preview/seekbar-light.webp');
    expect(m.seekbarPreview.dark, 'preview/seekbar-dark.webp');
    expect(m.seekbarPreview.isSinglePath, isFalse);
    expect(m.seekbar!.track, isA<WaveTrack>());
    expect(m.seekbar!.glow, 8);
  });

  test('accepts a UTF-8 BOM', () {
    final text = '\uFEFF${jsonEncode(_validSkin())}';
    final parsed = switch (parseSkinManifest(text)) {
      Ok(:final value) => value,
      Err(:final error) => fail('refused: $error'),
    };
    expect(parsed.manifest.id, 'neon');
    expect(parsed.warnings.isEmpty, isTrue);
  });

  test('unknown keys at every level are ignored silently', () {
    final parsed = _ok(
      _validSkin({
        'futureRoot': {'nested': 123},
        'cover': {'frame': 'rounded'},
        'preview': {
          'seekbar': {
            'light': 'preview/seekbar-light.webp',
            'dark': 'preview/seekbar-dark.webp',
            'highContrast': 'preview/hc.webp',
          },
          'cover': 'preview/cover.webp',
        },
        'seekbar': {
          'extraTop': true,
          'track': {'kind': 'bars', 'density': 'loose', 'futureOpt': 'abc'},
          'colors': {'primary': 'primary', 'accent': '#112233'},
          'thumb': {
            'image': 'assets/t.png',
            'size': [16, 16],
            'unknownThumbKey': 42,
          },
          'emitter': {
            'image': 'assets/p.png',
            'size': [8, 8],
            'rate': 2,
            'life': [1, 2],
            'velocity': {
              'x': [0, 1],
              'y': [-5, 0],
              'z': [0, 1],
            },
            'unknownEmitterKey': 'ignored',
          },
        },
      }),
    );
    expect(parsed.warnings.isEmpty, isTrue);
    expect(parsed.warnings.total, 0);
  });

  test('single preview string applies to both light and dark themes', () {
    final parsed = _ok(
      _validSkin({
        'preview': {'seekbar': 'seekbar.webp'},
      }),
    );
    expect(parsed.warnings.isEmpty, isTrue);
    expect(parsed.manifest.seekbarPreview.light, 'seekbar.webp');
    expect(parsed.manifest.seekbarPreview.dark, 'seekbar.webp');
    expect(parsed.manifest.seekbarPreview.isSinglePath, isTrue);
  });

  test('wrong values produce structured warnings and replacements without '
      'echoing text values', () {
    const secretText = 'INJECTED_UNTRUSTED_TEXT_PAYLOAD';
    final parsed = _ok(
      _validSkin({
        'seekbar': {
          'track': {'kind': 'bars', 'density': secretText},
          'colors': {'primary': secretText},
          'glow': 99,
          'baseline': -5,
        },
      }),
    );
    expect(parsed.manifest.seekbar!.glow, 16);
    expect(parsed.manifest.seekbar!.baseline, 0.2);
    expect(
      (parsed.manifest.seekbar!.track as WaveTrack).density,
      WaveDensity.mid,
    );
    expect(parsed.manifest.seekbar!.primary, isNull);

    expect(parsed.warnings.total, 4);
    expect(parsed.warnings.items, const [
      SkinWarning(
        path: 'seekbar.track.density',
        problem: SkinWarningProblem.unknownValue,
        fallback: SkinWarningFallback.value,
        replacement: 'mid',
      ),
      SkinWarning(
        path: 'seekbar.colors.primary',
        problem: SkinWarningProblem.invalidColor,
        fallback: SkinWarningFallback.defaultValue,
      ),
      SkinWarning(
        path: 'seekbar.baseline',
        problem: SkinWarningProblem.outOfRange,
        min: 0.2,
        max: 0.9,
        fallback: SkinWarningFallback.value,
        replacement: 0.2,
      ),
      SkinWarning(
        path: 'seekbar.glow',
        problem: SkinWarningProblem.outOfRange,
        min: 0.0,
        max: 16.0,
        fallback: SkinWarningFallback.value,
        replacement: 16.0,
      ),
    ]);
    for (final warning in parsed.warnings.items) {
      expect(warning.toString(), isNot(contains(secretText)));
    }
  });

  test('21 wrong recolor values cap at 20 warnings plus overflow 1 without '
      'echoing recolor keys', () {
    final badRecolor = {
      for (var i = 0; i < 21; i++) 'group_$i': 'not-a-color-$i',
    };
    final parsed = _ok(
      _validSkin({
        'seekbar': {
          'track': {'kind': 'flat'},
          'thumb': {
            'lottie': 'assets/vinyl.json',
            'size': [24, 24],
            'recolor': badRecolor,
          },
        },
      }),
    );
    expect(parsed.warnings.items, hasLength(maxSkinWarnings));
    expect(parsed.warnings.overflow, 1);
    expect(parsed.warnings.total, 21);
    for (final warning in parsed.warnings.items) {
      expect(
        warning,
        const SkinWarning(
          path: 'seekbar.thumb.recolor',
          problem: SkinWarningProblem.invalidColor,
          fallback: SkinWarningFallback.defaultValue,
        ),
      );
      expect(warning.path, isNot(contains('group_')));
      expect(warning.toString(), isNot(contains('group_')));
    }
  });

  test('oversized thumb size [64, 64] scales to 32x32 and emits warning', () {
    final parsed = _ok(
      _validSkin({
        'seekbar': {
          'track': {'kind': 'flat'},
          'thumb': {
            'image': 'assets/t.png',
            'size': [64, 64],
          },
        },
      }),
    );
    final thumb = parsed.manifest.seekbar!.thumb as SpriteThumb;
    expect(thumb.width, 32);
    expect(thumb.height, 32);
    expect(parsed.warnings.items, const [
      SkinWarning(
        path: 'seekbar.thumb.size',
        problem: SkinWarningProblem.outOfRange,
        min: 4.0,
        max: 32.0,
        fallback: SkinWarningFallback.value,
        replacement: [32.0, 32.0],
      ),
    ]);
  });

  test('long description is normalized to one paragraph, cut to 200 runes '
      'with ellipsis, and warns without echoing text', () {
    final rawDesc = 'Line1\nLine2\r\n\t   ${'a' * 250}';
    final parsed = _ok(_validSkin({'description': rawDesc}));
    final desc = parsed.manifest.description;
    expect(desc.runes.length, skinDescriptionMaxRunes);
    expect(desc.startsWith('Line1 Line2 '), isTrue);
    expect(desc.endsWith('…'), isTrue);
    expect(desc.contains('\n'), isFalse);
    expect(desc.contains('  '), isFalse);
    expect(parsed.warnings.total, 1);
    expect(
      parsed.warnings.items.single,
      const SkinWarning(
        path: 'description',
        problem: SkinWarningProblem.truncated,
        length: 262,
        limit: 200,
        fallback: SkinWarningFallback.truncated,
      ),
    );
    expect(parsed.warnings.items.single.toString(), isNot(contains('Line1')));
  });

  test(
    'name of 40 emoji (80 UTF-16 code units) is accepted without warning',
    () {
      final fortyEmoji = '🎵' * 40;
      expect(fortyEmoji.length, 80);
      expect(fortyEmoji.runes.length, 40);
      final parsed = _ok(_validSkin({'name': fortyEmoji}));
      expect(parsed.manifest.name, fortyEmoji);
      expect(parsed.warnings.isEmpty, isTrue);

      final fortyOneEmoji = '🎵' * 41;
      final cut = _ok(_validSkin({'name': fortyOneEmoji}));
      expect(cut.manifest.name.runes.length, 40);
      expect(cut.manifest.name.endsWith('…'), isTrue);
      expect(
        cut.warnings.items.single,
        const SkinWarning(
          path: 'name',
          problem: SkinWarningProblem.truncated,
          length: 41,
          limit: 40,
          fallback: SkinWarningFallback.truncated,
        ),
      );
    },
  );

  test('skin.json over 256 KiB is broken, exactly 256 KiB is accepted', () {
    final baseJson = jsonEncode(_validSkin());
    final padLen = maxSkinManifestBytes - utf8.encode(baseJson).length;
    final exactBytes = Uint8List.fromList(utf8.encode(baseJson + ' ' * padLen));
    expect(exactBytes.length, maxSkinManifestBytes);
    expect(
      parseSkinManifestBytes(exactBytes),
      isA<Ok<ParsedSkinManifest, PackageProblem>>(),
    );

    final overBytes = Uint8List.fromList([...exactBytes, 0x20]);
    expect(overBytes.length, maxSkinManifestBytes + 1);
    final problem = switch (parseSkinManifestBytes(overBytes)) {
      Ok() => fail('accepted over 256 KiB'),
      Err(:final error) => error,
    };
    expect(problem, isA<PackageTooLarge>());
    expect(problem.detail, 'skin.json');
  });

  test('schema > 1 returns NeedsNewerApp', () {
    final problem = _err(_validSkin({'schema': 2}));
    expect(problem, isA<NeedsNewerApp>());
    expect(problem.detail, '2');
  });

  test(
    'missing or invalid required fields (name, seekbar, id, schema, version) '
    'are broken',
    () {
      expect(_err(_validSkin()..remove('name')), isA<InvalidManifest>());
      expect(_err(_validSkin({'name': '   \n\t '})).detail, 'name');
      expect(_err(_validSkin()..remove('seekbar')).detail, 'seekbar');
      expect(_err(_validSkin({'seekbar': 'flat'})).detail, 'seekbar');
      expect(_err(_validSkin()..remove('id')).detail, 'id');
      expect(_err(_validSkin({'id': 'Bad_ID'})).detail, 'id');
      expect(_err(_validSkin({'schema': 0})).detail, 'schema');
      expect(_err(_validSkin({'version': 0})).detail, 'version');
      expect(_err(_validSkin({'version': 1000001})).detail, 'version');
      expect(_ok(_validSkin({'version': 1000000})).manifest.version, 1000000);
    },
  );

  test('broken thumb inside seekbar is dropped with a single warning', () {
    final parsed = _ok(
      _validSkin({
        'seekbar': {
          'track': {'kind': 'flat'},
          'thumb': {
            'image': '../escape.png',
            'fps': 999,
            'size': [16, 16],
          },
        },
      }),
    );
    expect(parsed.manifest.seekbar!.thumb, isNull);
    expect(parsed.warnings.total, 1);
    expect(
      parsed.warnings.items.single,
      const SkinWarning(
        path: 'seekbar.thumb.image',
        problem: SkinWarningProblem.droppedPart,
        part: 'thumb',
        fallback: SkinWarningFallback.dropped,
      ),
    );
  });

  group('parts', () {
    const chat = {'kind': 'chat'};
    const unknown = {'kind': 'code'};

    test('a package with a seek bar, lyrics, or both', () {
      showLyricsPart();
      expect(_ok(_validSkin()).manifest.parts.keys, ['seekbar']);

      final lyricsOnly = _ok(
        _validSkin({'lyrics': chat, 'preview': <String, Object?>{}})
          ..remove('seekbar'),
      ).manifest;
      expect(lyricsOnly.parts.keys, ['lyrics']);
      expect(lyricsOnly.seekbar, isNull);
      expect(lyricsOnly.specOf<LyricsSpec>()!.kind, LyricsSkinKind.chat);

      final both = _ok(
        _validSkin({
          'lyrics': chat,
          'preview': {
            'seekbar': 'preview/seekbar.webp',
            'lyrics': 'preview/lyrics.webp',
          },
        }),
      );
      expect(both.manifest.parts.keys, ['seekbar', 'lyrics']);
      expect(
        both.manifest.previewPathsOf('lyrics').light,
        'preview/lyrics.webp',
      );
      expect(both.warnings.isEmpty, isTrue);
    });

    test('a preview that is not an object warns once for two parts', () {
      showLyricsPart();
      final parsed = _ok(_validSkin({'lyrics': chat, 'preview': 'x'}));
      expect(parsed.warnings.items.map((w) => w.path), ['preview']);
    });

    test('no part, or only a part the app does not know, is broken', () {
      showLyricsPart();
      for (final json in [
        _validSkin()..remove('seekbar'),
        _validSkin({'cover': chat})..remove('seekbar'),
      ]) {
        expect(_err(json), isA<InvalidManifest>());
      }
      expect(_ok(_validSkin({'cover': chat})).warnings.isEmpty, isTrue);
    });

    test('an unknown lyrics kind needs a newer app only when alone', () {
      showLyricsPart();
      expect(
        _err(_validSkin({'lyrics': unknown})..remove('seekbar')),
        isA<NeedsNewerApp>(),
      );
      final two = _ok(_validSkin({'lyrics': unknown}));
      expect(two.manifest.parts.keys, ['seekbar']);
      expect(two.manifest.skippedParts, {'lyrics'});
      expect(two.warnings.items.single.path, 'lyrics');
      expect(
        two.warnings.items.single.problem,
        SkinWarningProblem.unsupportedPart,
      );
    });

    test('broken lyrics are dropped, or break a lyrics-only package', () {
      showLyricsPart();
      const bad = {'kind': 'scene', 'font': 5};
      final two = _ok(_validSkin({'lyrics': bad}));
      expect(two.manifest.parts.keys, ['seekbar']);
      expect(two.warnings.items.single.part, 'lyrics');
      expect(
        two.warnings.items.single.problem,
        SkinWarningProblem.droppedPart,
      );
      final alone = _err(_validSkin({'lyrics': bad})..remove('seekbar'));
      expect(alone, isA<InvalidManifest>());
      expect(alone.detail, 'lyrics.rest');
    });

    test('a broken seek bar is not dropped in favour of the lyrics', () {
      showLyricsPart();
      final problem = _err(_validSkin({'seekbar': 'x', 'lyrics': chat}));
      expect(problem.detail, 'seekbar');
    });

    test('while lyrics are hidden a lyrics-only package needs a newer app', () {
      expect(
        _err(_validSkin({'lyrics': chat})..remove('seekbar')),
        isA<NeedsNewerApp>(),
      );
      final two = _ok(_validSkin({'lyrics': chat}));
      expect(two.manifest.parts.keys, ['seekbar']);
      expect(two.warnings.items.single.part, 'lyrics');
      expect(
        two.warnings.items.single.problem,
        SkinWarningProblem.unsupportedPart,
      );
    });
  });
}
