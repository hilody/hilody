import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a sentence that no longer fits as drawn goes first', (
    tester,
  ) async {
    Future<void> pump({double? lines}) => tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(lineHeightScaleFactorOverride: lines),
          child: const Center(
            child: SizedBox(
              width: 300,
              height: 130,
              child: KCompactState(
                mark: Icon(KIcons.lyrics),
                title: 'No lyrics',
                message: 'Nothing was found',
              ),
            ),
          ),
        ),
      ),
    );

    await pump();
    expect(find.text('Nothing was found'), findsOneWidget);
    await pump(lines: 2.6);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Nothing was found'), findsNothing);
  });
}
