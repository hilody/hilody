import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/ui/style/code_art.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_skin_art.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';

const _layers = <DialogLayer>[
  (image: 'assets/a.png', darkImage: null, drift: 5, pixelated: false),
];

void main() {
  /// How many of the reports of a second of song, 30 a second, ask for a
  /// frame.
  Future<int> frames(
    WidgetTester tester, {
    bool frozen = false,
    bool still = false,
    bool moving = true,
  }) async {
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetDevicePixelRatio);
    final clock = ValueNotifier(const Duration(seconds: 10));
    addTearDown(clock.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: DialogSkinScene(
              layers: _layers,
              clock: clock,
              frozen: frozen,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    var asked = 0;
    for (var i = 0; i < 30; i++) {
      if (moving) clock.value += const Duration(microseconds: 33333);
      if (tester.binding.hasScheduledFrame) asked++;
      await tester.pump();
    }
    return asked;
  }

  testWidgets('a drifting layer is drawn once for each pixel it moves', (
    tester,
  ) async {
    expect(await frames(tester), inInclusiveRange(12, 14));
  });

  testWidgets('a paused song asks for no frame', (tester) async {
    expect(await frames(tester, moving: false), 0);
  });

  testWidgets('a frozen scene asks for no frame', (tester) async {
    expect(await frames(tester, frozen: true), 0);
  });

  testWidgets('a scene stands still with animations off', (tester) async {
    expect(await frames(tester, still: true), 0);
  });

  testWidgets('a tile drawn larger stays smooth unless it says it is dots', (
    tester,
  ) async {
    final image = (await tester.runAsync(
      () => createTestImage(width: 48, height: 52, cache: false),
    ))!;
    addTearDown(image.dispose);
    for (final (pixelated, quality) in [
      (false, FilterQuality.medium),
      (true, FilterQuality.none),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: CodeArtScope(
            images: {'assets/a.png': image},
            child: DialogSkinScene(
              layers: [
                (
                  image: 'assets/a.png',
                  darkImage: null,
                  drift: 0,
                  pixelated: pixelated,
                ),
              ],
              clock: null,
            ),
          ),
        ),
      );
      expect(
        find.byType(DialogSkinScene),
        paints..something((method, arguments) {
          if (method != #drawImageRect) return false;
          return (arguments[3] as Paint).filterQuality == quality;
        }),
        reason: 'pixelated: $pixelated',
      );
    }
  });

  test('a time of the song has one offset however it was reached', () {
    const at = Duration(seconds: 90);
    expect(dialogDriftPixels(at, 5, 2.75), 1237);
    expect(dialogDriftPixels(at, -5, 2.75), -1238);
    expect(dialogDriftPixels(Duration.zero, 5, 2.75), 0);
  });
}
