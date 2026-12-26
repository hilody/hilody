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

class _ThrowingBuildWidget extends StatelessWidget {
  const _ThrowingBuildWidget();

  @override
  Widget build(BuildContext context) => throw StateError('build boom');
}

class _ThrowingLayoutBox extends SingleChildRenderObjectWidget {
  const _ThrowingLayoutBox();

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _ThrowingLayoutRenderBox();
}

class _ThrowingLayoutRenderBox extends RenderBox {
  @override
  void performLayout() {
    throw StateError('layout boom');
  }
}

class _ThrowingPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    throw StateError('paint boom');
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ThrowingDisposeWidget extends StatefulWidget {
  const _ThrowingDisposeWidget();

  @override
  State<_ThrowingDisposeWidget> createState() => _ThrowingDisposeWidgetState();
}

class _ThrowingDisposeWidgetState extends State<_ThrowingDisposeWidget> {
  @override
  void dispose() {
    super.dispose();
    throw StateError('dispose boom');
  }

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: Color(0xFF112233));
}

List<({int signature, int dosTime, int dosDate})> _readZipDosHeaders(
  Uint8List zipBytes,
) {
  final data = ByteData.sublistView(zipBytes);
  final result = <({int signature, int dosTime, int dosDate})>[];
  var offset = 0;
  while (offset + 4 <= zipBytes.length) {
    final sig = data.getUint32(offset, Endian.little);
    if (sig == 0x04034b50) {
      result.add((
        signature: sig,
        dosTime: data.getUint16(offset + 10, Endian.little),
        dosDate: data.getUint16(offset + 12, Endian.little),
      ));
      final compressedSize = data.getUint32(offset + 18, Endian.little);
      final nameLen = data.getUint16(offset + 26, Endian.little);
      final extraLen = data.getUint16(offset + 28, Endian.little);
      offset += 30 + nameLen + extraLen + compressedSize;
    } else if (sig == 0x02014b50) {
      result.add((
        signature: sig,
        dosTime: data.getUint16(offset + 12, Endian.little),
        dosDate: data.getUint16(offset + 14, Endian.little),
      ));
      final nameLen = data.getUint16(offset + 28, Endian.little);
      final extraLen = data.getUint16(offset + 30, Endian.little);
      final commentLen = data.getUint16(offset + 32, Endian.little);
      offset += 46 + nameLen + extraLen + commentLen;
    } else {
      break;
    }
  }
  return result;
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
            track: pkg.manifest.seekbar!.track,
            primary: pkg.manifest.seekbar!.primary,
            secondary: pkg.manifest.seekbar!.secondary,
            baseline: pkg.manifest.seekbar!.baseline,
            glow: pkg.manifest.seekbar!.glow,
            thumb: pkg.manifest.seekbar!.thumb,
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

    testWidgets('a scene skin exports with its played pictures', (
      tester,
    ) async {
      final zip = File('test/plugins/fixtures/skins/scene.zip')
          .readAsBytesSync();
      await tester.runAsync(() async {
        final pair = await renderSkinZipPreviewPair(zip, view: tester.view);
        for (final png in [pair.light, pair.dark]) {
          final codec = await ui.instantiateImageCodec(png);
          final image = (await codec.getNextFrame()).image;
          final rgba = (await image.toByteData())!.buffer.asUint8List();
          // The gold string of the played picture, #F0BE46: the flat line
          // that would stand in has the lantern colour, not this one.
          var lit = 0;
          for (var i = 0; i < rgba.length; i += 4) {
            if (rgba[i] == 240 && rgba[i + 1] == 190 && rgba[i + 2] == 70) {
              lit++;
            }
          }
          expect(lit, greaterThan(100));
          image.dispose();
          codec.dispose();
        }
      });
    });

    testWidgets('SkinPreviewFrame ignores ambient theme, custom tuning, and '
        'MediaQuery.disableAnimations', (tester) async {
      final zip = _fixtureZip('vinyl.zip');
      final pkg =
          (readSkinPackage(zip) as Ok<SkinPackage, PackageProblem>).value;

      await tester.runAsync(() async {
        final decoded = (await decodeSkin(
          pkg.manifest.seekbar!,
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
                pkg.manifest.seekbar!,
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

    testWidgets(
      'captureWidgetPng aborts on build, layout, paint, and ErrorWidget '
      'failures, forwards & restores FlutterError.onError, and stays healthy '
      'on subsequent captures',
      (tester) async {
        const size = Size(120, 40);
        const healthyWidget = ColoredBox(color: Color(0xFF336699));

        await tester.runAsync(() async {
          final cases = <(String, Widget, bool)>[
            ('build throw', const _ThrowingBuildWidget(), true),
            ('layout throw', const _ThrowingLayoutBox(), true),
            (
              'paint throw',
              CustomPaint(size: size, painter: _ThrowingPainter()),
              true,
            ),
            ('direct ErrorWidget', ErrorWidget('direct error'), false),
          ];

          for (final (label, badWidget, expectForwarded) in cases) {
            final forwarded = <FlutterErrorDetails>[];
            final prevHandler = FlutterError.onError;
            void sentinelHandler(FlutterErrorDetails details) {
              forwarded.add(details);
            }

            FlutterError.onError = sentinelHandler;
            try {
              await expectLater(
                captureWidgetPng(
                  badWidget,
                  logicalSize: size,
                  pixelRatio: 2.0,
                  view: tester.view,
                ),
                throwsA(isA<StateError>()),
                reason: '$label must fail capture instead of encoding',
              );
              expect(
                identical(FlutterError.onError, sentinelHandler),
                isTrue,
                reason: '$label must restore FlutterError.onError',
              );
              if (expectForwarded) {
                expect(
                  forwarded,
                  isNotEmpty,
                  reason: '$label must forward error to previous handler',
                );
              }
            } finally {
              FlutterError.onError = prevHandler;
            }
          }

          // Teardown error during dispose still cleans up outer resources.
          final teardownForwarded = <FlutterErrorDetails>[];
          final prevHandler = FlutterError.onError;
          FlutterError.onError = teardownForwarded.add;
          try {
            final bytes = await captureWidgetPng(
              const _ThrowingDisposeWidget(),
              logicalSize: size,
              pixelRatio: 2.0,
              view: tester.view,
            );
            expect(bytes, isNotEmpty);
          } finally {
            FlutterError.onError = prevHandler;
          }

          // Subsequent healthy capture still succeeds and produces exact PNG.
          final healthyBytes = await captureWidgetPng(
            healthyWidget,
            logicalSize: size,
            pixelRatio: 2.0,
            view: tester.view,
          );
          final info = await _inspectPng(healthyBytes);
          expect(info.width, 240);
          expect(info.height, 80);
          expect(info.topLeft, const Color(0xFF336699));
        });
      },
    );
  });

  group('buildSkinPreviewZip & suggestedSkinPreviewZipName', () {
    test('builds deterministic zip with exact 2 entries and UTC-normalized DOS '
        'timestamps across time zones', () {
      final light = Uint8List.fromList([1, 2, 3, 4]);
      final dark = Uint8List.fromList([5, 6, 7, 8, 9]);
      final zipA = buildSkinPreviewZip({'seekbar': (light: light, dark: dark)});
      final zipB = buildSkinPreviewZip({'seekbar': (light: light, dark: dark)});
      expect(zipA, equals(zipB));

      // 2025-01-01 00:00:00 UTC -> DOS time 0x0000, DOS date 0x5A21.
      final headers = _readZipDosHeaders(zipA);
      expect(headers.length, 4); // 2 local + 2 central directory headers.
      for (final h in headers) {
        expect(h.dosTime, 0x0000);
        expect(h.dosDate, 0x5A21);
      }

      // Simulate archives encoded with shifted local DOS fields (e.g. UTC+7
      // 07:00 on 2025-01-01 and UTC-5 19:00 on 2024-12-31) and verify
      // normalization restores byte-for-byte identical output.
      final utcModified = DateTime.fromMillisecondsSinceEpoch(
        skinPreviewZipTimestamp * 1000,
        isUtc: true,
      );
      for (final (shiftedTime, shiftedDate) in [
        (0x3800, 0x5A21), // 07:00:00, 2025-01-01 (UTC+7)
        (0x9800, 0x599F), // 19:00:00, 2024-12-31 (UTC-5)
      ]) {
        final shifted = Uint8List.fromList(zipA);
        final bd = ByteData.sublistView(shifted);
        var offset = 0;
        while (offset + 4 <= shifted.length) {
          final sig = bd.getUint32(offset, Endian.little);
          if (sig == 0x04034b50) {
            bd.setUint16(offset + 10, shiftedTime, Endian.little);
            bd.setUint16(offset + 12, shiftedDate, Endian.little);
            offset +=
                30 +
                bd.getUint16(offset + 26, Endian.little) +
                bd.getUint16(offset + 28, Endian.little) +
                bd.getUint32(offset + 18, Endian.little);
          } else if (sig == 0x02014b50) {
            bd.setUint16(offset + 12, shiftedTime, Endian.little);
            bd.setUint16(offset + 14, shiftedDate, Endian.little);
            offset +=
                46 +
                bd.getUint16(offset + 28, Endian.little) +
                bd.getUint16(offset + 30, Endian.little) +
                bd.getUint16(offset + 32, Endian.little);
          } else {
            break;
          }
        }
        expect(shifted, isNot(equals(zipA)));
        expect(normalizeZipDosTimestamp(shifted, utcModified), equals(zipA));
      }

      final decoded = ZipDecoder().decodeBytes(zipA);
      expect(decoded.map((f) => f.name).toList(), [
        skinPreviewZipLightPath,
        skinPreviewZipDarkPath,
      ]);
      expect(decoded[0].readBytes(), equals(light));
      expect(decoded[1].readBytes(), equals(dark));
      expect(decoded[0].lastModTime, skinPreviewZipTimestamp);
      expect(decoded[1].lastModTime, skinPreviewZipTimestamp);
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
