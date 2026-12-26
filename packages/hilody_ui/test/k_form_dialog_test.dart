import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  Future<void> pump(WidgetTester tester, Size size, {bool busy = false}) async {
    useWindow(tester, size);
    await tester.pumpWidget(
      host(
        KFormDialog(
          title: 'Form',
          busy: busy,
          content: const Text('content'),
          actions: const [Text('action')],
        ),
      ),
    );
  }

  testWidgets('the desktop has a close button, the phone does not', (
    tester,
  ) async {
    await pump(tester, const Size(1300, 800));
    expect(find.byIcon(KIcons.close), findsOneWidget);
    await pump(tester, const Size(400, 800));
    expect(find.byIcon(KIcons.close), findsNothing);
  });

  testWidgets('busy turns the close button off', (tester) async {
    await pump(tester, const Size(1300, 800), busy: true);
    final button = tester.widget<KIconButton>(find.byType(KIconButton));
    expect(button.onPressed, isNull);
  });
}
