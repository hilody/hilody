import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog_parser.dart';
import 'package:hilody/src/plugins/domain/package/image_header.dart';
import 'package:hilody/src/plugins/domain/package/package_limits.dart';
import 'package:hilody/src/plugins/domain/package/package_problem.dart';
import 'package:hilody/src/plugins/domain/skins/skin_limits.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package_reader.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';

import '../fixtures/image_bytes.dart';
import '../fixtures/zip_builders.dart';

Map<String, Object?> _skinJson([Map<String, Object?>? over]) => {
  'schema': 1,
  'id': 'demo',
  'version': 1,
  'name': 'Demo skin',
  'author': 'hilody',
  'license': 'CC0-1.0',
  'description': 'Demo seekbar skin.',
  'preview': {
    'seekbar': {
      'light': 'preview/seekbar-light.webp',
      'dark': 'preview/seekbar-dark.webp',
    },
  },
  'seekbar': {
    'track': {'kind': 'flat'},
  },
  ...?over,
};

SkinPackage _ok(Uint8List zip) => switch (readSkinPackage(zip)) {
  Ok(:final value) => value,
  Err(:final error) => fail('refused: $error'),
};

PackageProblem _refused(Uint8List zip) => switch (readSkinPackage(zip)) {
  Ok() => fail('accepted unexpectedly'),
  Err(:final error) => error,
};

Uint8List _padded(Uint8List bytes, int length) =>
    Uint8List(length)..setAll(0, bytes);

void main() {
  final previewOk = webpLossy(seekbarPreviewWidth, seekbarPreviewHeight);
  final thumbPng = pngBytes(16, 16);

  group('hilody-skins fixtures (28 real packages)', () {
    test('all 28 packages read with zero warnings and match skins.json', () {
      final catalogBytes = File('test/plugins/fixtures/skins/skins.json')
          .readAsBytesSync();
      final catalog = switch (parseCatalog(
        catalogBytes,
        Uri.parse(
          'https://raw.githubusercontent.com/hilody/hilody-skins/main/skins.json',
        ),
        isReferenceAllowed: (_) => true,
      )) {
        Ok(:final value) => value,
        Err(:final error) => fail('catalog parse failed: $error'),
      };
      expect(catalog.skins, hasLength(28));
      expect(catalog.droppedSkins, 0);

      final zipFiles =
          Directory('test/plugins/fixtures/skins/zips')
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.zip'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      expect(zipFiles, hasLength(28));

      final byId = {for (final s in catalog.skins) s.id: s};
      for (final file in zipFiles) {
        final bytes = file.readAsBytesSync();
        final pkg = _ok(bytes);
        expect(
          pkg.warnings.items,
          isEmpty,
          reason: '${file.path} produced warnings: ${pkg.warnings.items}',
        );
        expect(pkg.seekbarPreview.hasEmptyTile, isFalse, reason: file.path);
        final entry = byId[pkg.manifest.id];
        expect(
          entry,
          isNotNull,
          reason: 'missing catalog entry ${pkg.manifest.id}',
        );
        expect(pkg.manifest.version, entry!.version, reason: file.path);
        expect(pkg.size, entry.size, reason: file.path);
        expect(pkg.sha256, entry.sha256, reason: file.path);
      }
    });
  });

  group('previews', () {
    test('single preview path populates both light and dark themes', () {
      final zip = buildZip({
        'skin.json': jsonEncode(
          _skinJson({
            'preview': {'seekbar': 'seekbar.webp'},
          }),
        ),
        'seekbar.webp': previewOk,
      });
      final pkg = _ok(zip);
      expect(pkg.warnings.isEmpty, isTrue);
      expect(pkg.seekbarPreview.light, previewOk);
      expect(pkg.seekbarPreview.dark, previewOk);
      expect(pkg.seekbarPreview.hasEmptyTile, isFalse);
      expect(pkg.seekbarPreview.isEmptyTile, isFalse);
    });

    test('wrong preview dimensions still accepted with a warning', () {
      final wrongSize = webpLossy(400, 200);
      final zip = buildZip({
        'skin.json': jsonEncode(
          _skinJson({
            'preview': {'seekbar': 'preview/seekbar.webp'},
          }),
        ),
        'preview/seekbar.webp': wrongSize,
      });
      final pkg = _ok(zip);
      expect(pkg.seekbarPreview.light, wrongSize);
      expect(pkg.seekbarPreview.dark, wrongSize);
      expect(pkg.seekbarPreview.hasEmptyTile, isFalse);
      expect(pkg.warnings.items, const [
        SkinWarning(
          path: 'preview.seekbar',
          problem: SkinWarningProblem.previewUnexpectedDimensions,
          width: 400,
          height: 200,
          expectedWidth: seekbarPreviewWidth,
          expectedHeight: seekbarPreviewHeight,
          fallback: SkinWarningFallback.centerCropped,
        ),
      ]);
    });

    test('broken, missing, oversized (>100 KiB), or >2048 px previews do not '
        'block reading and set the empty-tile flag', () {
      final cases =
          <String, ({Map<String, Object> files, SkinWarning expected})>{
            'corrupt bytes': (
              files: {
                'preview/seekbar-light.webp': 'not-an-image',
                'preview/seekbar-dark.webp': previewOk,
              },
              expected: const SkinWarning(
                path: 'preview.seekbar.light',
                problem: SkinWarningProblem.previewInvalidFormat,
                fallback: SkinWarningFallback.emptyPreview,
              ),
            ),
            'animated PNG': (
              files: {
                'preview/seekbar-light.webp': pngBytes(
                  800,
                  320,
                  animated: true,
                ),
                'preview/seekbar-dark.webp': previewOk,
              },
              expected: const SkinWarning(
                path: 'preview.seekbar.light',
                problem: SkinWarningProblem.previewAnimated,
                fallback: SkinWarningFallback.emptyPreview,
              ),
            ),
            'over 100 KiB': (
              files: {
                'preview/seekbar-light.webp': _padded(
                  previewOk,
                  maxSkinPreviewBytes + 1,
                ),
                'preview/seekbar-dark.webp': previewOk,
              },
              expected: const SkinWarning(
                path: 'preview.seekbar.light',
                problem: SkinWarningProblem.previewTooLarge,
                limit: maxSkinPreviewBytes,
                fallback: SkinWarningFallback.emptyPreview,
              ),
            ),
            'over 2048 px': (
              files: {
                'preview/seekbar-light.webp': webpLossy(2049, 320),
                'preview/seekbar-dark.webp': previewOk,
              },
              expected: const SkinWarning(
                path: 'preview.seekbar.light',
                problem: SkinWarningProblem.previewDimensionsTooLarge,
                width: 2049,
                height: 320,
                limit: maxSkinPreviewSide,
                fallback: SkinWarningFallback.emptyPreview,
              ),
            ),
            'missing file': (
              files: {'preview/seekbar-dark.webp': previewOk},
              expected: const SkinWarning(
                path: 'preview.seekbar.light',
                problem: SkinWarningProblem.previewNotFound,
                fallback: SkinWarningFallback.emptyPreview,
              ),
            ),
          };

      for (final entry in cases.entries) {
        final zip = buildZip({
          'skin.json': jsonEncode(_skinJson()),
          ...entry.value.files,
        });
        final pkg = _ok(zip);
        expect(pkg.seekbarPreview.light, isNull, reason: entry.key);
        expect(pkg.seekbarPreview.lightEmptyTile, isTrue, reason: entry.key);
        expect(pkg.seekbarPreview.darkEmptyTile, isFalse, reason: entry.key);
        expect(pkg.seekbarPreview.hasEmptyTile, isTrue, reason: entry.key);
        expect(pkg.seekbarPreview.isEmptyTile, isFalse, reason: entry.key);
        expect(pkg.warnings.items, [entry.value.expected], reason: entry.key);
      }

      // Both broken -> isEmptyTile is true.
      final bothMissing = _ok(buildZip({'skin.json': jsonEncode(_skinJson())}));
      expect(bothMissing.seekbarPreview.isEmptyTile, isTrue);
      expect(bothMissing.warnings.total, 2);
    });
  });

  group('assets and zip safety', () {
    test('missing referenced asset makes the skin package broken', () {
      final zip = buildZip({
        'skin.json': jsonEncode(
          _skinJson({
            'seekbar': {
              'track': {'kind': 'flat'},
              'thumb': {
                'image': 'assets/t.png',
                'size': [16, 16],
              },
            },
          }),
        ),
        'preview/seekbar-light.webp': previewOk,
        'preview/seekbar-dark.webp': previewOk,
      });
      final problem = _refused(zip);
      expect(problem, isA<MissingAsset>());
      expect(problem.detail, 'assets/t.png');
    });

    test('invalid asset header makes the skin package broken', () {
      final zip = buildZip({
        'skin.json': jsonEncode(
          _skinJson({
            'seekbar': {
              'track': {'kind': 'flat'},
              'thumb': {
                'image': 'assets/t.png',
                'size': [16, 16],
              },
            },
          }),
        ),
        'assets/t.png': 'GIF89a',
        'preview/seekbar-light.webp': previewOk,
        'preview/seekbar-dark.webp': previewOk,
      });
      final problem = _refused(zip);
      expect(problem, isA<InvalidAsset>());
      expect((problem as InvalidAsset).reason, ImageProblem.format);
    });

    test('strips one top-level folder and ignores Finder metadata', () {
      final zip = buildZip({
        '__MACOSX/': '',
        '__MACOSX/demo/._skin.json': 'junk',
        'demo/skin.json': jsonEncode(
          _skinJson({
            'seekbar': {
              'track': {'kind': 'flat'},
              'thumb': {
                'image': 'assets/t.png',
                'size': [16, 16],
              },
            },
          }),
        ),
        'demo/assets/t.png': thumbPng,
        'demo/preview/seekbar-light.webp': previewOk,
        'demo/preview/seekbar-dark.webp': previewOk,
      });
      final pkg = _ok(zip);
      expect(pkg.warnings.isEmpty, isTrue);
      expect(pkg.assets.keys, ['t.png']);
      expect(pkg.seekbarPreview.hasEmptyTile, isFalse);
    });

    test(
      'refuses missing skin.json, js code, unsafe paths, and over-cap zips',
      () {
        expect(
          _refused(buildZip({'plugin.json': '{}'})),
          isA<MissingManifest>(),
        );

        final withJs = buildZip({
          'skin.json': jsonEncode(_skinJson()),
          'src/evil.js': 'alert(1)',
        });
        expect(_refused(withJs), isA<CodeNotAllowed>());

        final traversal = buildZip({
          'skin.json': jsonEncode(_skinJson()),
          'assets/../x.png': thumbPng,
        });
        expect(_refused(traversal), isA<UnsafeEntry>());

        final tooBigManifest = buildZip({
          'skin.json': Uint8List(maxSkinManifestBytes + 1),
        });
        expect(_refused(tooBigManifest), isA<PackageTooLarge>());

        expect(
          _refused(Uint8List(maxSeekbarPackageBytes + 1)),
          isA<PackageTooLarge>(),
        );

        final overUnpacked = buildZip({
          'skin.json': jsonEncode(_skinJson()),
          'preview/seekbar-light.webp': previewOk,
          'preview/seekbar-dark.webp': previewOk,
          'assets/a.png': Uint8List(600 * 1024),
          'assets/b.png': Uint8List(600 * 1024),
        });
        expect(overUnpacked.length, lessThanOrEqualTo(maxSeekbarPackageBytes));
        expect(_refused(overUnpacked), isA<PackageTooLarge>());

        final tooManyEntries = buildZip({
          'skin.json': jsonEncode(_skinJson()),
          for (var i = 0; i < maxZipEntries; i++) 'assets/e$i.png': thumbPng,
        });
        expect(_refused(tooManyEntries), isA<TooManyEntries>());
      },
    );

    Map<String, Object?> thumbSeekbar({
      int frames = 1,
      String image = 'assets/t.png',
    }) => {
      'track': {'kind': 'flat'},
      'thumb': {
        'image': image,
        'frames': frames,
        'size': [16, 16],
      },
    };

    Map<String, Object?> thumbAndEmitterSeekbar() => {
      ...thumbSeekbar(),
      'emitter': {
        'image': 'assets/p.webp',
        'size': [8, 8],
        'rate': 2,
        'life': [1, 2],
        'velocity': {
          'x': [0, 1],
          'y': [-5, 0],
        },
      },
    };

    Uint8List thumbZip(
      Object image, {
      String name = 'assets/t.png',
      int frames = 1,
    }) => buildZip({
      'skin.json': jsonEncode(
        _skinJson({'seekbar': thumbSeekbar(frames: frames)}),
      ),
      name: image,
      'preview/seekbar-light.webp': previewOk,
      'preview/seekbar-dark.webp': previewOk,
    });

    Uint8List sceneZip(Map<String, Object> files) => buildZip({
      'skin.json': jsonEncode(
        _skinJson({
          'seekbar': {
            'track': {
              'kind': 'scene',
              'rest': 'assets/rest.png',
              'played': 'assets/played.png',
              'tileWidth': 128,
            },
          },
        }),
      ),
      ...files,
      'preview/seekbar-light.webp': previewOk,
      'preview/seekbar-dark.webp': previewOk,
    });

    test('a scene keeps both pictures and refuses two sizes', () {
      final rest = pngBytes(64, 16);
      expect(
        _ok(sceneZip({'assets/rest.png': rest, 'assets/played.png': rest}))
            .assets
            .keys,
        unorderedEquals(['rest.png', 'played.png']),
      );

      for (final played in [pngBytes(64, 18), pngBytes(66, 16)]) {
        final problem = _refused(
          sceneZip({'assets/rest.png': rest, 'assets/played.png': played}),
        );
        expect((problem as InvalidAsset).reason, 'pair');
        expect(problem.detail, 'assets/played.png');
      }
    });

    test('a scene without its played file is a missing asset', () {
      final missing = _refused(sceneZip({'assets/rest.png': pngBytes(64, 16)}));
      expect(missing, isA<MissingAsset>());
      expect(missing.detail, 'assets/played.png');
    });

    test('keeps only referenced assets, drops unused ones, and locks map', () {
      final zip = buildZip({
        'skin.json': jsonEncode(
          _skinJson({'seekbar': thumbAndEmitterSeekbar()}),
        ),
        'assets/t.png': thumbPng,
        'assets/p.webp': webpLossy(8, 8),
        'assets/unused.png': 'junk',
        'assets/unused.json': '{}',
        'notes/readme.txt': 'hi',
        'preview/seekbar-light.webp': previewOk,
        'preview/seekbar-dark.webp': previewOk,
      });
      final pkg = _ok(zip);
      expect(pkg.assets.keys, unorderedEquals(['t.png', 'p.webp']));
      expect(pkg.assets['t.png'], thumbPng);
      expect(() => pkg.assets['x'] = thumbPng, throwsUnsupportedError);

      final noImages = _ok(
        buildZip({
          'skin.json': jsonEncode(_skinJson()),
          'assets/unused.png': 'junk',
          'preview/seekbar-light.webp': previewOk,
          'preview/seekbar-dark.webp': previewOk,
        }),
      );
      expect(noImages.assets, isEmpty);
    });

    test(
      'sprite width dividing by frames is accepted; non-multiple is refused',
      () {
        expect(_ok(thumbZip(pngBytes(64, 16), frames: 4)).assets, hasLength(1));

        final problem = _refused(thumbZip(pngBytes(16, 16), frames: 3));
        expect(problem, isA<InvalidAsset>());
        expect(problem.detail, 'assets/t.png');
        expect((problem as InvalidAsset).reason, 'frames');
      },
    );

    test('refuses animated PNG, >2048 px side, lying extension, and subfolder asset', () {
      final animated = _refused(thumbZip(pngBytes(16, 16, animated: true)));
      expect(animated, isA<InvalidAsset>());
      expect((animated as InvalidAsset).reason, ImageProblem.animated);

      final oversize = _refused(thumbZip(pngBytes(2049, 16))) as InvalidAsset;
      expect(oversize.reason, ImageProblem.size);
      expect((oversize.width, oversize.height), (2049, 16));

      final lying = _refused(thumbZip(webpLossy(16, 16))) as InvalidAsset;
      expect(lying.reason, ImageProblem.extension);

      final nested = _refused(thumbZip(thumbPng, name: 'assets/sub/t.png'));
      expect(nested, isA<MissingAsset>());
      expect(nested.detail, 'assets/t.png');
    });

    test(
      'accepts 512 KiB image and refuses >512 KiB image or >1 MiB unpacked/zip',
      () {
        expect(
          _ok(thumbZip(_padded(thumbPng, 512 * 1024))).assets,
          hasLength(1),
        );

        final overAsset = _refused(thumbZip(_padded(thumbPng, 512 * 1024 + 1)));
        expect(overAsset, isA<PackageTooLarge>());
        expect(overAsset.detail, 'assets/t.png');

        final overUnpacked = _refused(
          buildZip({
            'skin.json': jsonEncode(
              _skinJson({'seekbar': thumbAndEmitterSeekbar()}),
            ),
            'assets/t.png': _padded(thumbPng, 512 * 1024),
            'assets/p.webp': _padded(webpLossy(8, 8), 512 * 1024),
            'preview/seekbar-light.webp': previewOk,
            'preview/seekbar-dark.webp': previewOk,
          }),
        );
        expect(overUnpacked, isA<PackageTooLarge>());

        final random = Random(7);
        final noise = Uint8List.fromList(
          List.generate(1100 * 1024, (_) => random.nextInt(256)),
        );
        final overZip = buildZip({
          'skin.json': jsonEncode(_skinJson({'seekbar': thumbSeekbar()})),
          'assets/t.png': thumbPng,
          'other/noise.bin': noise,
        });
        expect(overZip.length, greaterThan(maxSeekbarPackageBytes));
        expect(_refused(overZip), isA<PackageTooLarge>());
      },
    );

    test('refuses hostile skin zips: size lies, bad CRC, encryption, duplicates, symlinks, 50 vs 51 entries', () {
      final base = thumbZip(_padded(thumbPng, 3000));

      final underDeclared = _refused(
        patchEntry(base, 'assets/t.png', size: 100),
      );
      expect(underDeclared, isA<PackageTooLarge>());
      expect(underDeclared.detail, 'assets/t.png');

      final overDeclared = _refused(
        patchEntry(base, 'assets/t.png', size: 600 * 1024),
      );
      expect(overDeclared, isA<PackageTooLarge>());
      expect(overDeclared.detail, 'assets/t.png');

      final shortData = _refused(patchEntry(base, 'assets/t.png', size: 4000));
      expect(shortData, isA<NotAZip>());
      expect(shortData.detail, contains('assets/t.png'));

      final badCrc = _refused(patchEntry(base, 'assets/t.png', crc: 1));
      expect(badCrc, isA<NotAZip>());
      expect(badCrc.detail, contains('assets/t.png'));

      expect(
        _refused(patchEntry(base, 'assets/t.png', flags: 1)),
        isA<NotAZip>(),
      );
      expect(
        _refused(patchEntry(base, 'assets/t.png', method: 12)),
        isA<NotAZip>(),
      );

      final data = Uint8List.fromList(utf8.encode('x'));
      final dupZip = handZip([
        HandEntry(
          'skin.json',
          Uint8List.fromList(utf8.encode(jsonEncode(_skinJson()))),
        ),
        HandEntry('assets/t.png', data, crc: getCrc32(data)),
        HandEntry('assets/t.png', data, crc: getCrc32(data)),
      ]);
      expect(_refused(dupZip), isA<UnsafeEntry>());

      final symlinkZip = buildZip(
        {
          'skin.json': jsonEncode(_skinJson({'seekbar': thumbSeekbar()})),
          'assets/t.png': 'x',
        },
        modes: {'assets/t.png': 0xa1ff},
      );
      expect(_refused(symlinkZip), isA<UnsafeEntry>());

      final fiftyEntries = buildZip({
        'skin.json': jsonEncode(_skinJson({'seekbar': thumbSeekbar()})),
        'assets/t.png': thumbPng,
        for (var i = 0; i < 48; i++) 'other/$i.txt': 'x',
      });
      expect(_ok(fiftyEntries).assets, hasLength(1));

      final fiftyOneEntries = buildZip({
        'skin.json': jsonEncode(_skinJson({'seekbar': thumbSeekbar()})),
        'assets/t.png': thumbPng,
        for (var i = 0; i < 49; i++) 'other/$i.txt': 'x',
      });
      expect(_refused(fiftyOneEntries), isA<TooManyEntries>());
    });
  });

  group('lyrics part', () {
    const scene = {
      'kind': 'list',
      'scene': {
        'rest': 'assets/rest.png',
        'played': 'assets/played.png',
        'tileHeight': 360,
      },
    };

    Uint8List zip({bool seekbar = true, Uint8List? played}) {
      final json = _skinJson({
        // A wrong value of its own, silent once the part is left out.
        'lyrics': {...scene, if (played == null) 'font': 5},
        'preview': {
          'seekbar': 'preview/seekbar-light.webp',
          'lyrics': 'preview/lyrics.webp',
        },
      });
      if (!seekbar) json.remove('seekbar');
      return buildZip({
        'skin.json': jsonEncode(json),
        'assets/rest.png': pngBytes(16, 32),
        'assets/played.png': ?played,
        'preview/seekbar-light.webp': previewOk,
        'preview/lyrics.webp': previewOk,
      });
    }

    test('keeps its pictures and preview beside the seek bar', () {
      final pkg = _ok(zip(played: pngBytes(16, 32)));
      expect(pkg.manifest.parts.keys, ['seekbar', 'lyrics']);
      expect(pkg.assets.keys, unorderedEquals(['rest.png', 'played.png']));
      expect(pkg.previewImagesOf('lyrics').dark, previewOk);
      expect(pkg.warnings.isEmpty, isTrue);
    });

    test('a missing picture or two sizes: dropped, or broken when alone', () {
      for (final played in [null, pngBytes(16, 48)]) {
        final pkg = _ok(zip(played: played));
        expect(pkg.manifest.parts.keys, ['seekbar']);
        expect(pkg.manifest.skippedParts, {'lyrics'});
        expect(pkg.assets, isEmpty);
        expect(pkg.previews.keys, ['seekbar']);
        expect(pkg.warnings.items.single.part, 'lyrics');
      }
      final kept = _ok(zip(played: pngBytes(16, 32)));
      expect(kept.warnings.isEmpty, isTrue);
      expect(_refused(zip(seekbar: false)), isA<MissingAsset>());
      final pair = _refused(zip(seekbar: false, played: pngBytes(16, 48)));
      expect((pair as InvalidAsset).reason, 'pair');
    });

    test('a picture of a code skin over 96 pixels is refused', () {
      Uint8List code(Uint8List picture) {
        final json = _skinJson({
          'lyrics': {
            'kind': 'list',
            'reveal': 'type',
            'caret': {'image': 'assets/caret.png'},
            'pictures': ['assets/cat.png'],
          },
          'preview': <String, Object?>{},
        })..remove('seekbar');
        return buildZip({
          'skin.json': jsonEncode(json),
          'assets/caret.png': pngBytes(16, 16),
          'assets/cat.png': picture,
        });
      }

      final kept = _ok(code(pngBytes(96, 96)));
      expect(kept.assets.keys, unorderedEquals(['caret.png', 'cat.png']));
      for (final picture in [pngBytes(97, 16), pngBytes(16, 97)]) {
        expect((_refused(code(picture)) as InvalidAsset).reason, 'side');
      }
    });

    test('the picture of a ball is kept, and refused over 96 pixels', () {
      Uint8List bounce(Uint8List picture) {
        final json = _skinJson({
          'lyrics': {
            'kind': 'list',
            'reveal': 'bounce',
            'ball': {'image': 'assets/ball.png'},
          },
          'preview': <String, Object?>{},
        })..remove('seekbar');
        return buildZip({
          'skin.json': jsonEncode(json),
          'assets/ball.png': picture,
        });
      }

      expect(_ok(bounce(pngBytes(96, 96))).assets.keys, ['ball.png']);
      final refused = _refused(bounce(pngBytes(97, 16))) as InvalidAsset;
      expect((refused.detail, refused.reason), ('assets/ball.png', 'side'));
    });
  });
}
