import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/domain/seek_style_draw.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/domain/seek_style_tuning.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/plugins/domain/package/package_problem.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/skins/skin_limits.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package_reader.dart';
import 'package:hilody/src/plugins/domain/skins/skin_preview_archive.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_capture.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_frame.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

Uint8List _fixtureZip(String name) =>
    File('test/plugins/fixtures/skins/zips/$name').readAsBytesSync();

Future<({int width, int height, Color topLeft, Color bottomRight})> _inspectPng(
  Uint8List pngBytes,
) async {
  final codec = await ui.instantiateImageCodec(pngBytes);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  try {
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final bytes = rgba!.buffer.asUint8List();
    Color pixelAt(int x, int y) {
      final offset = (y * image.width + x) * 4;
      return Color.fromARGB(
        bytes[offset + 3],
        bytes[offset],
        bytes[offset + 1],
        bytes[offset + 2],
      );
    }

    return (
      width: image.width,
      height: image.height,
      topLeft: pixelAt(0, 0),
      bottomRight: pixelAt(image.width - 1, image.height - 1),
    );
  } finally {
    image.dispose();
    codec.dispose();
  }
}

void main() {
  group('SkinPreviewFrame & off-screen capture', () {
    testWidgets(
      'firefly renders 800x320, corner pixels match surface, deterministic, '
      'changes with t, and includes emitter particles',
      (tester) async {
        final zip = _fixtureZip('firefly.zip');
        final lightSurface = buildHilodyTheme(brightness: Brightness.light)
            .colorScheme
            .surface;
        final darkSurface = buildHilodyTheme(brightness: Brightness.dark)
            .colorScheme
            .surface;

        await tester.runAsync(() async {
          final first = await renderSkinZipPreviewPair(zip, view: tester.view);
          final second = await renderSkinZipPreviewPair(zip, view: tester.view);

          expect(first.id, 'firefly');
          expect(second.light, equals(first.light));
          expect(second.dark, equals(first.dark));

          final lightInfo = await _inspectPng(first.light);
          final darkInfo = await _inspectPng(first.dark);

          expect(lightInfo.width, seekbarPreviewWidth);
          expect(lightInfo.height, seekbarPreviewHeight);
          expect(darkInfo.width, seekbarPreviewWidth);
          expect(darkInfo.height, seekbarPreviewHeight);
          expect(lightInfo.topLeft, lightSurface);
          expect(lightInfo.bottomRight, lightSurface);
          expect(darkInfo.topLeft, darkSurface);
          expect(darkInfo.bottomRight, darkSurface);
          expect(first.light, isNot(equals(first.dark)));

          // Different t (not a multiple of 2 s) yields different pixels.
          final otherT = await renderSkinZipPreviewPair(
            zip,
            frozenTime: 1.7,
            view: tester.view,
          );
          expect(otherT.dark, isNot(equals(first.dark)));

          // Compare with same firefly spec minus its emitter -> particles change pixels.
          final pkg =
              (readSkinPackage(zip) as Ok<SkinPackage, PackageProblem>).value;
          final noEmitterSpec = SeekbarSpec(
            track: pkg.manifest.seekbar.track,
            primary: pkg.manifest.seekbar.primary,
            secondary: pkg.manifest.seekbar.secondary,
            baseline: pkg.manifest.seekbar.baseline,
            glow: pkg.manifest.seekbar.glow,
            thumb: pkg.manifest.seekbar.thumb,
            emitter: null,
          );
          final styleNoEmitter = InstalledSkinSeekStyle(
            installId: '',
            name: pkg.manifest.name,
            version: pkg.manifest.version,
            sha256: pkg.sha256,
            revision: 0,
            spec: noEmitterSpec,
          );
          final drawNoEmitter = seekStyleDrawOf(
            DrawnSkin(styleNoEmitter),
            SeekStyleTuning.empty,
          );
          final noEmitterPair = await renderSkinPreviewPair(
            draw: drawNoEmitter,
            decode: () =>
                decodeSkin(noEmitterSpec, pkg.assets, skinPreviewPixelRatio),
            view: tester.view,
          );
          expect(noEmitterPair.dark, isNot(equals(first.dark)));
        });
      },
    );

    testWidgets(
      'vinyl (Lottie) and firefly-strands render 800x320 and respond to t',
      (tester) async {
        await tester.runAsync(() async {
          for (final file in ['vinyl.zip', 'firefly-strands.zip']) {
            final zip = _fixtureZip(file);
            final a = await renderSkinZipPreviewPair(zip, view: tester.view);
            final b = await renderSkinZipPreviewPair(
              zip,
              frozenTime: 1.3,
              view: tester.view,
            );
            final info = await _inspectPng(a.dark);
            expect(info.width, seekbarPreviewWidth);
            expect(info.height, seekbarPreviewHeight);
            expect(b.dark, isNot(equals(a.dark)));
          }
        });
      },
    );

    testWidgets('SkinPreviewFrame ignores ambient theme, custom tuning, and '
        'MediaQuery.disableAnimations', (tester) async {
      final zip = _fixtureZip('vinyl.zip');
      final pkg =
          (readSkinPackage(zip) as Ok<SkinPackage, PackageProblem>).value;

      await tester.runAsync(() async {
        final decoded = (await decodeSkin(
          pkg.manifest.seekbar,
          pkg.assets,
          skinPreviewPixelRatio,
        ))!;
        try {
          final cleanDraw = skinPreviewDrawOfPackage(pkg);
          final tunedDraw = SeekStyleDraw(
            drawn: cleanDraw.drawn,
            base: cleanDraw.base,
            wave: cleanDraw.wave,
            squiggle: cleanDraw.squiggle,
            strands: cleanDraw.strands,
            flat: cleanDraw.flat,
            source: SeekColourSource.mine,
          );
          final baseline = await captureWidgetPng(
            SkinPreviewFrame(
              draw: cleanDraw,
              decoded: decoded,
              brightness: Brightness.light,
            ),
            logicalSize: skinPreviewLogicalSize,
            pixelRatio: skinPreviewPixelRatio,
            view: tester.view,
          );
          final wrapped = await captureWidgetPng(
            MediaQuery(
              data: const MediaQueryData(
                disableAnimations: true,
                devicePixelRatio: 3.0,
              ),
              child: Theme(
                data: ThemeData(
                  colorScheme: ColorScheme.fromSeed(
                    seedColor: const Color(0xFFFF0000),
                    brightness: Brightness.dark,
                  ),
                ),
                child: SkinPreviewFrame(
                  draw: tunedDraw,
                  decoded: decoded,
                  brightness: Brightness.light,
                ),
              ),
            ),
            logicalSize: skinPreviewLogicalSize,
            pixelRatio: skinPreviewPixelRatio,
            view: tester.view,
          );
          expect(wrapped, equals(baseline));
        } finally {
          decoded.dispose();
        }
      });
    });

    testWidgets(
      'refuses to render when an emitter asset is missing or decode reports problems',
      (tester) async {
        final zip = _fixtureZip('firefly.zip');
        final archive = ZipDecoder().decodeBytes(zip);
        final stripped = Archive();
        for (final entry in archive) {
          if (entry.name.contains('assets/')) continue;
          stripped.add(entry);
        }
        final missingEmitterZip = Uint8List.fromList(
          ZipEncoder().encodeBytes(stripped),
        );

        await tester.runAsync(() async {
          await expectLater(
            renderSkinZipPreviewPair(missingEmitterZip, view: tester.view),
            throwsA(isA<PackageProblemError>()),
          );

          final pkg =
              (readSkinPackage(zip) as Ok<SkinPackage, PackageProblem>).value;
          final draw = skinPreviewDrawOfPackage(pkg);
          await expectLater(
            renderSkinPreviewPair(
              draw: draw,
              decode: () => decodeSkin(
                pkg.manifest.seekbar,
                const {},
                skinPreviewPixelRatio,
              ),
              view: tester.view,
            ),
            throwsA(
              isA<SkinPreviewAssetException>().having(
                (e) => e.problems,
                'problems',
                isNotEmpty,
              ),
            ),
          );
        });
      },
    );
  });

  group('buildSkinPreviewZip & suggestedSkinPreviewZipName', () {
    test('builds deterministic zip with exact 2 entries', () {
      final light = Uint8List.fromList([1, 2, 3, 4]);
      final dark = Uint8List.fromList([5, 6, 7, 8, 9]);
      final zipA = buildSkinPreviewZip(lightPng: light, darkPng: dark);
      final zipB = buildSkinPreviewZip(lightPng: light, darkPng: dark);
      expect(zipA, equals(zipB));

      final decoded = ZipDecoder().decodeBytes(zipA);
      expect(decoded.map((f) => f.name).toList(), [
        skinPreviewZipLightPath,
        skinPreviewZipDarkPath,
      ]);
      expect(decoded[0].readBytes(), equals(light));
      expect(decoded[1].readBytes(), equals(dark));
    });

    test('sanitizes skin id into safe zip file name', () {
      expect(suggestedSkinPreviewZipName('firefly'), 'firefly-preview.zip');
      expect(
        suggestedSkinPreviewZipName('aurora-strands'),
        'aurora-strands-preview.zip',
      );
      expect(
        suggestedSkinPreviewZipName(' ../bad/id*? '),
        'bad-id-preview.zip',
      );
      expect(suggestedSkinPreviewZipName(null), 'skin-preview.zip');
      expect(suggestedSkinPreviewZipName('***'), 'skin-preview.zip');
    });
  });
}
