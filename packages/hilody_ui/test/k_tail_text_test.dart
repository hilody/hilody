import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // The test font is as wide in bold, so the system letter spacing stands for
  // the settings that change how the text is drawn.
  testWidgets('the tail fits as it is drawn under system text settings', (
    tester,
  ) async {
    final value = '${'subdomain.' * 8}example.com';
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(boldText: true, letterSpacingOverride: 4),
          child: Material(
            child: Center(child: SizedBox(width: 400, child: KTailText(value))),
          ),
        ),
      ),
    );

    final line = tester.renderObject<RenderParagraph>(find.byType(RichText));
    expect(line.text.toPlainText(), endsWith('example.com'));
    expect(line.getMaxIntrinsicWidth(double.infinity), lessThanOrEqualTo(400));
  });
}
