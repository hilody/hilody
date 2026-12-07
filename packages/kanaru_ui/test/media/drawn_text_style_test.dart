import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/src/layout/drawn_text_style.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<TextStyle> drawn(
    WidgetTester tester,
    MediaQueryData data,
    TextStyle style,
  ) async {
    late TextStyle result;
    await tester.pumpWidget(
      MediaQuery(
        data: data,
        child: Builder(
          builder: (context) {
            result = drawnTextStyle(context, style);
            return const SizedBox();
          },
        ),
      ),
    );
    return result;
  }

  const base = TextStyle(fontSize: 11, fontWeight: FontWeight.w400);

  testWidgets('unchanged without any setting', (tester) async {
    expect(await drawn(tester, const MediaQueryData(), base), base);
  });

  testWidgets('bold text makes it bold, as Text does', (tester) async {
    final style = await drawn(
      tester,
      const MediaQueryData(boldText: true),
      base,
    );
    expect(style.fontWeight, FontWeight.bold);
    expect(style.fontSize, 11);
  });

  testWidgets('line height, letter and word spacing overrides apply', (
    tester,
  ) async {
    final style = await drawn(
      tester,
      const MediaQueryData(
        lineHeightScaleFactorOverride: 1.5,
        letterSpacingOverride: 0.12,
        wordSpacingOverride: 0.16,
      ),
      base,
    );
    expect(style.height, 1.5);
    expect(style.letterSpacing, 0.12);
    expect(style.wordSpacing, 0.16);
  });
}
