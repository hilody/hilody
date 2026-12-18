import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

Future<Uint8List> _realPng(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF3366CC),
  );
  final image = await recorder.endRecording().toImage(width, height);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

Future<ui.Image> _decodeRenderedPreview(WidgetTester tester) async {
  final imageFinder = find.byType(Image);
  expect(imageFinder, findsOneWidget);
  for (var i = 0; i < 100; i++) {
    final raw = tester.widget<RawImage>(
      find.descendant(of: imageFinder, matching: find.byType(RawImage)),
    );
    if (raw.image != null) return raw.image!;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  fail('Timed out waiting for KPreviewImage to decode');
}

/// Signature + IHDR only: enough to be handed to the tile, never decoded here.
Uint8List _pngHeader(int width, [int? height]) {
  final bytes = Uint8List(33);
  bytes.setAll(0, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  final data = ByteData.sublistView(bytes);
  data.setUint32(8, 13);
  bytes.setAll(12, [0x49, 0x48, 0x44, 0x52]);
  data.setUint32(16, width);
  data.setUint32(20, height ?? width);
  return bytes;
}

Widget _tile(double size, {Uint8List? bytes}) => host(
  Center(
    child: KImageTile(bytes: bytes, glyph: KIcons.ai, size: size),
  ),
);

void main() {
  // size, radius, glyph size: today's looks of every caller.
  const cases = <(double, double, double)>[
    (16, 8, 11.2),
    (24, 8, 16.8),
    (32, 8, 22.4),
    (40, 12, 24),
    (48, 12, 24),
    (56, 12, 32),
  ];

  for (final (size, radius, glyph) in cases) {
    testWidgets('size $size: radius $radius, glyph $glyph', (tester) async {
      await tester.pumpWidget(_tile(size));
      final clip = tester.widget<ClipRRect>(find.byType(ClipRRect));
      expect(clip.borderRadius, BorderRadius.circular(radius));
      expect(tester.widget<Icon>(find.byType(Icon)).size, closeTo(glyph, 1e-9));
      expect(tester.getSize(find.byType(KImageTile)), Size.square(size));
    });
  }

  testWidgets('bytes null shows the glyph, no picture', (tester) async {
    await tester.pumpWidget(_tile(40));
    expect(find.byType(Image), findsNothing);
    expect(find.byType(Icon), findsOneWidget);
  });

  testWidgets('undecodable bytes fall back to the glyph', (tester) async {
    await tester.pumpWidget(_tile(40, bytes: Uint8List.fromList([1, 2, 3])));
    await tester.pump();
    await tester.pump();
    expect(find.byType(Icon), findsOneWidget);
  });

  testWidgets('excludes its content from semantics', (tester) async {
    await tester.pumpWidget(_tile(40, bytes: _pngHeader(64)));
    final exclude = tester.widget<ExcludeSemantics>(
      find.descendant(
        of: find.byType(KImageTile),
        matching: find.byType(ExcludeSemantics),
      ),
    );
    expect(exclude.excluding, isTrue);
  });

  Future<ResizeImage?> resized(
    WidgetTester tester,
    int width,
    int height,
  ) async {
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_tile(40, bytes: _pngHeader(width, height)));
    final image = tester.widget<Image>(find.byType(Image)).image;
    return image is ResizeImage ? image : null;
  }

  testWidgets('a wide picture caps its height, width follows the ratio', (
    tester,
  ) async {
    final resize = await resized(tester, 256, 128);
    expect(resize, isNotNull);
    expect(resize!.height, 100);
    expect(resize.width, isNull);
  });

  testWidgets('a tall picture caps its width, height follows the ratio', (
    tester,
  ) async {
    final resize = await resized(tester, 128, 256);
    expect(resize, isNotNull);
    expect(resize!.width, 100);
    expect(resize.height, isNull);
  });

  testWidgets('a square picture is capped at the tile pixel size', (
    tester,
  ) async {
    final resize = await resized(tester, 256, 256);
    expect(resize, isNotNull);
    expect(resize!.width, 100);
    expect(resize.height, isNull);
  });

  testWidgets('a picture smaller than the tile is not resized', (tester) async {
    expect(await resized(tester, 64, 80), isNull);
  });

  group('KPreviewImage', () {
    const mobileBox = Size(150, 56);
    const desktopBox = Size(205, 56);

    late Uint8List widePng;
    late Uint8List extraWidePng;
    late Uint8List tallPng;
    late Uint8List smallPng;
    late Uint8List shortPng;

    setUpAll(() async {
      widePng = await _realPng(800, 320);
      extraWidePng = await _realPng(1600, 200);
      tallPng = await _realPng(800, 1200);
      smallPng = await _realPng(120, 48);
      shortPng = await _realPng(500, 100);
    });

    Future<({ImageProvider provider, ui.Image decoded})> pumpPreview(
      WidgetTester tester, {
      required Uint8List bytes,
      required Size boxSize,
      required double dpr,
      Size? intrinsicSize,
    }) async {
      PaintingBinding.instance.imageCache.clear();
      addTearDown(PaintingBinding.instance.imageCache.clear);
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = Size(400 * dpr, 400 * dpr);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        host(
          Center(
            child: SizedBox(
              width: boxSize.width,
              height: boxSize.height,
              child: KPreviewImage(
                bytes: bytes,
                intrinsicSize: intrinsicSize,
                height: boxSize.height,
                borderRadius: KRadius.sm,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );

      final imageWidget = tester.widget<Image>(find.byType(Image));
      final decoded = await _decodeRenderedPreview(tester);
      return (provider: imageWidget.image, decoded: decoded);
    }

    for (final (label, boxSize) in [
      ('mobile', mobileBox),
      ('desktop', desktopBox),
    ]) {
      testWidgets(
        '$label box: wide 5:2 picture decodes to cover both sides without upscaling',
        (tester) async {
          const dpr = 3.0;
          final res = await pumpPreview(
            tester,
            bytes: widePng,
            boxSize: boxSize,
            dpr: dpr,
            intrinsicSize: const Size(800, 320),
          );

          expect(res.decoded.width, greaterThanOrEqualTo(boxSize.width * dpr));
          expect(
            res.decoded.height,
            greaterThanOrEqualTo(boxSize.height * dpr),
          );
          expect(
            res.decoded.width,
            lessThanOrEqualTo((boxSize.width * dpr).ceil() + 1),
          );
          expect(res.decoded.width, lessThan(800));
          expect(res.decoded.height, lessThan(320));
        },
      );

      testWidgets(
        '$label box: very wide picture (height-constrained) covers both sides',
        (tester) async {
          const dpr = 2.0;
          final res = await pumpPreview(
            tester,
            bytes: extraWidePng,
            boxSize: boxSize,
            dpr: dpr,
            intrinsicSize: const Size(1600, 200),
          );

          expect(res.decoded.width, greaterThanOrEqualTo(boxSize.width * dpr));
          expect(
            res.decoded.height,
            greaterThanOrEqualTo(boxSize.height * dpr),
          );
          expect(
            res.decoded.height,
            lessThanOrEqualTo((boxSize.height * dpr).ceil() + 1),
          );
          expect(res.decoded.width, lessThan(1600));
          expect(res.decoded.height, lessThan(200));
        },
      );

      testWidgets(
        '$label box: tall picture decodes to cover both sides and downscales',
        (tester) async {
          const dpr = 2.0;
          final res = await pumpPreview(
            tester,
            bytes: tallPng,
            boxSize: boxSize,
            dpr: dpr,
            intrinsicSize: const Size(800, 1200),
          );

          expect(res.decoded.width, greaterThanOrEqualTo(boxSize.width * dpr));
          expect(
            res.decoded.height,
            greaterThanOrEqualTo(boxSize.height * dpr),
          );
          expect(
            res.decoded.width,
            lessThanOrEqualTo((boxSize.width * dpr).ceil() + 1),
          );
          expect(res.decoded.width, lessThan(800));
          expect(res.decoded.height, lessThan(1200));
        },
      );

      testWidgets('$label box: picture smaller than the box is not resized', (
        tester,
      ) async {
        const dpr = 2.0;
        final res = await pumpPreview(
          tester,
          bytes: smallPng,
          boxSize: boxSize,
          dpr: dpr,
          intrinsicSize: const Size(120, 48),
        );

        expect(res.provider, isNot(isA<ResizeImage>()));
        expect(res.decoded.width, 120);
        expect(res.decoded.height, 48);
      });

      testWidgets(
        '$label box: picture shorter than box on one axis (scale >= 1) is not resized',
        (tester) async {
          const dpr = 2.0;
          // 56 * 2 = 112 > 100, so scale >= 1 even though width 500 > boxW*dpr.
          final res = await pumpPreview(
            tester,
            bytes: shortPng,
            boxSize: boxSize,
            dpr: dpr,
            intrinsicSize: const Size(500, 100),
          );

          expect(res.provider, isNot(isA<ResizeImage>()));
          expect(res.decoded.width, 500);
          expect(res.decoded.height, 100);
        },
      );

      testWidgets('$label box: without intrinsicSize, picture is not resized', (
        tester,
      ) async {
        const dpr = 3.0;
        final res = await pumpPreview(
          tester,
          bytes: widePng,
          boxSize: boxSize,
          dpr: dpr,
        );

        expect(res.provider, isNot(isA<ResizeImage>()));
        expect(res.decoded.width, 800);
        expect(res.decoded.height, 320);
      });
    }
  });
}
