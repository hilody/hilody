import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  var taps = 0;

  Widget button({required bool busy, String? busyLabel}) => host(
    Center(
      child: KMainButton(
        label: 'Save all',
        busy: busy,
        busyLabel: busyLabel,
        onPressed: () => taps++,
      ),
    ),
    reduceMotion: true,
  );

  testWidgets('working keeps the size and the fill', (tester) async {
    taps = 0;
    await tester.pumpWidget(button(busy: false));
    final size = tester.getSize(find.byType(FilledButton));
    await tester.pumpWidget(button(busy: true));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(FilledButton)), size);
    final material = tester.widget<Material>(
      find.descendant(
        of: find.byType(FilledButton),
        matching: find.byType(Material),
      ),
    );
    expect(
      material.color,
      Theme.of(tester.element(find.byType(KMainButton))).colorScheme.primary,
    );
    await tester.tap(find.byType(FilledButton), warnIfMissed: false);
    expect(taps, 0);
  });

  testWidgets('working says what it does', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(button(busy: true, busyLabel: 'Saving'));
    expect(find.bySemanticsLabel('Saving'), findsOneWidget);
    expect(find.bySemanticsLabel('Save all'), findsNothing);
    await tester.pumpWidget(button(busy: true));
    expect(find.bySemanticsLabel('Save all'), findsOneWidget);
    handle.dispose();
  });
}
