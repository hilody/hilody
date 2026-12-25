import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

Future<NowPlayingSideLayout?> _layout(
  WidgetTester tester,
  Size size, {
  FakeViewPadding padding = const FakeViewPadding(top: 24, bottom: 24),
  double column = 232,
  bool bleed = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.viewPadding = padding;
  addTearDown(tester.view.reset);
  NowPlayingSideLayout? layout;
  await tester.pumpWidget(
    Builder(
      builder: (context) {
        layout = nowPlayingSideLayout(
          context,
          columnHeight: column,
          bleed: bleed,
        );
        return const SizedBox();
      },
    ),
  );
  return layout;
}

void main() {
  for (final size in [const Size(873, 393), const Size(640, 360)]) {
    testWidgets('$size: side by side, inside the margins', (tester) async {
      for (final (left, right) in [(0.0, 0.0), (32.0, 48.0)]) {
        await tester.pumpWidget(const SizedBox());
        final layout = (await _layout(
          tester,
          size,
          padding: FakeViewPadding(
            top: 24,
            bottom: 24,
            left: left,
            right: right,
          ),
        ))!;
        expect(layout.cover.width, layout.cover.height);
        expect(layout.cover.left, left + 16);
        expect(layout.column.left, layout.cover.right + 16);
        expect(layout.column.right, size.width - right - 16);
        expect(layout.column.width, greaterThanOrEqualTo(260));
        expect(layout.cover.top, greaterThanOrEqualTo(24));
        expect(layout.cover.bottom, lessThanOrEqualTo(size.height - 24));
        expect(layout.column.bottom, size.height - 24);
      }
    });
  }

  testWidgets('the full bleed is the left half of the window', (tester) async {
    final layout = (await _layout(tester, const Size(873, 393), bleed: true))!;
    expect(layout.cover, const Rect.fromLTWH(0, 0, 436, 393));
    expect(layout.column.left, closeTo(16 + 841 * 0.46 + 16, 0.01));
  });

  testWidgets('a narrow window gives no sideways layout', (tester) async {
    expect(await _layout(tester, const Size(393, 380)), isNull);
  });

  testWidgets('a column that does not fit gives none either', (tester) async {
    expect(await _layout(tester, const Size(568, 320), column: 294), isNull);
  });

  testWidgets('without the bars the same window has the height', (
    tester,
  ) async {
    expect(
      await _layout(
        tester,
        const Size(568, 320),
        column: 294,
        padding: FakeViewPadding.zero,
      ),
      isNotNull,
    );
  });
}
