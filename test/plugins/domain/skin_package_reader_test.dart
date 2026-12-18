import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
  });
}
