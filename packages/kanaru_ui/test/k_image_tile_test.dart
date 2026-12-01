import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

/// Signature + IHDR only: enough to be handed to the tile, never decoded here.
Uint8List _pngHeader(int side) {
  final bytes = Uint8List(33);
  bytes.setAll(0, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  final data = ByteData.sublistView(bytes);
  data.setUint32(8, 13);
  bytes.setAll(12, [0x49, 0x48, 0x44, 0x52]);
  data.setUint32(16, side);
  data.setUint32(20, side);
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

  testWidgets('a 256 px picture is decoded at the tile pixel size', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_tile(40, bytes: _pngHeader(256)));
    final image = tester.widget<Image>(find.byType(Image)).image;
    expect(image, isA<ResizeImage>());
    final resize = image as ResizeImage;
    expect(resize.width, 100);
    expect(resize.height, 100);
  });
}
