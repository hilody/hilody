import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, String text) => tester.pumpWidget(
  MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 200,
        child: KSidewaysFit(
          child: Text(text, style: const TextStyle(fontSize: 10)),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('words that fit wrap to the width there is', (tester) async {
    await _pump(tester, 'word ' * 30);
    final size = tester.getSize(find.byType(Text));
    expect(size.width, lessThanOrEqualTo(200));
    expect(size.height, greaterThan(20));
  });

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets('a word too long scrolls sideways by ${kind.name}', (
      tester,
    ) async {
      await _pump(tester, 'w' * 60);
      expect(tester.getSize(find.byType(Text)).width, greaterThan(200));
      await tester.dragFrom(
        const Offset(150, 5),
        const Offset(-2000, 0),
        kind: kind,
      );
      await tester.pumpAndSettle();
      expect(tester.getTopRight(find.byType(Text)).dx, closeTo(200, 1));
    });
  }
}
