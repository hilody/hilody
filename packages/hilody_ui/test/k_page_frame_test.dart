import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const header = Key('header');
  const body = Key('body');

  Future<void> pump(
    WidgetTester tester,
    double width, {
    double? maxWidth,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: Size(width, 800)),
          child: KPageFrame(
            maxWidth: maxWidth,
            header: const SizedBox(
              key: header,
              width: double.infinity,
              height: 48,
            ),
            child: const SizedBox.expand(key: body),
          ),
        ),
      ),
    );
  }

  testWidgets('the header sits in the page gutter', (tester) async {
    for (final (width, gutter) in [(400.0, 16.0), (1280.0, 24.0)]) {
      await pump(tester, width);
      expect(tester.getTopLeft(find.byKey(header)).dx, gutter);
    }
  });

  testWidgets('ink of the body is clipped to the body', (tester) async {
    await pump(tester, 400);
    expect(
      find.ancestor(
        of: find.byKey(body),
        matching: find.byType(KScrollInkSurface),
      ),
      findsOneWidget,
    );
  });

  testWidgets('maxWidth centres header and body', (tester) async {
    await pump(tester, 1280, maxWidth: 720);
    expect(tester.getTopLeft(find.byKey(header)).dx, 280 + 24);
    expect(tester.getTopLeft(find.byKey(body)).dx, 280);
  });
}
