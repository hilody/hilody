import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

/// Left half black, right half white.
Future<Uint8List> _halves() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 200, 200),
    Paint()..color = const Color(0xFF000000),
  );
  canvas.drawRect(
    const Rect.fromLTWH(100, 0, 100, 200),
    Paint()..color = const Color(0xFFFFFFFF),
  );
  final image = await recorder.endRecording().toImage(200, 200);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  testWidgets('draws the blurred picture once, into an image', (tester) async {
    final bytes = (await tester.runAsync(_halves))!;
    Widget at(double size) => Center(
      child: KBlurredPicture(
        image: MemoryImage(bytes),
        size: size,
        sigma: 14,
        color: const Color(0xFF224466),
      ),
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(at(200));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    final first = tester.widget<RawImage>(find.byType(RawImage)).image!;
    expect((first.width, first.height), (200, 200));
    final pixels = (await tester.runAsync(first.toByteData))!;
    int red(int x) => pixels.getUint8((100 * 200 + x) * 4);
    // Blurred: the edge between the halves is a ramp.
    expect(red(100), inExclusiveRange(60, 200));
    expect(red(88), inExclusiveRange(10, red(100)));
    expect(red(4), lessThan(20));
    await tester.pumpWidget(at(200));
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      tester.widget<RawImage>(find.byType(RawImage)).image!.isCloneOf(first),
      isTrue,
    );
    // A picture already in the cache arrives at once, during the first build.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(at(200));
    expect(tester.takeException(), isNull);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('without a picture draws the plain colour', (tester) async {
    await tester.pumpWidget(
      const Center(
        child: KBlurredPicture(
          image: null,
          size: 100,
          sigma: 14,
          color: Color(0xFF224466),
        ),
      ),
    );
    expect(find.byType(RawImage), findsNothing);
    expect(
      tester.widget<ColoredBox>(find.byType(ColoredBox)).color,
      const Color(0xFF224466),
    );
  });
}
