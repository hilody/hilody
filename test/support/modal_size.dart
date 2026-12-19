import 'dart:math' show min;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Measure the surface itself. A Dialog widget fills its route, and the
/// content of a bottom sheet excludes the grip and bottom padding.
void testModalSizes(
  String name, {
  required Future<void> Function(WidgetTester, Size) open,
  required Size desktop,
  required double portraitHeight,
  required double landscapeHeight,
}) {
  for (final (window, host, expected) in [
    (const Size(400, 800), BottomSheet, Size(400, portraitHeight)),
    (const Size(800, 392), BottomSheet, Size(640, landscapeHeight)),
    (const Size(1300, 800), Dialog, desktop),
    // At 600 dp the dialog's two 24 dp insets leave 552 dp for the card.
    (
      const Size(1300, 600),
      Dialog,
      Size(desktop.width, min(desktop.height, 552.0)),
    ),
  ]) {
    testWidgets('modal size $name $window', (tester) async {
      await open(tester, window);
      final surface = find.byType(host);
      expect(surface, findsOneWidget);
      expect(find.byType(host == Dialog ? BottomSheet : Dialog), findsNothing);
      final card = find
          .descendant(of: surface, matching: find.byType(Material))
          .first;
      final actual = tester.getSize(card);
      expect(actual.width, closeTo(expected.width, 0.01));
      expect(actual.height, closeTo(expected.height, 0.01));
    });
  }
}
