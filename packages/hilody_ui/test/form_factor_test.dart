import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

void main() {
  test('width threshold is the desktop breakpoint', () {
    expect(FormFactor.fromWidth(1199), FormFactor.mobile);
    expect(FormFactor.fromWidth(1200), FormFactor.desktop);
  });

  testWidgets('of() reads the window width', (tester) async {
    FormFactor? seen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (width, expected) in [
      (1199.0, FormFactor.mobile),
      (1200.0, FormFactor.desktop),
    ]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            seen = FormFactor.of(context);
            return const SizedBox();
          },
        ),
      );
      expect(seen, expected);
    }
  });

  for (final (size, keyboard, low) in [
    (const Size(873, 393), 0.0, true),
    (const Size(873, 393), 250.0, true),
    (const Size(1280, 800), 0.0, false),
    (const Size(393, 873), 0.0, false),
    (const Size(873, 500), 0.0, false),
  ]) {
    testWidgets(
      'isLowLandscape at $size, keyboard $keyboard',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        addTearDown(tester.view.reset);
        bool? seen;
        await tester.pumpWidget(
          Builder(
            builder: (context) {
              seen = isLowLandscape(context);
              return const SizedBox();
            },
          ),
        );
        final touch = defaultTargetPlatform != TargetPlatform.linux;
        expect(seen, low && touch);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.linux,
      }),
    );
  }
}
