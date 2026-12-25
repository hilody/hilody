import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  testWidgets('taps run onPressed; null disables it', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      host(
        KDestructiveButton(onPressed: () => taps++, child: const Text('Del')),
      ),
    );
    await tester.tap(find.text('Del'));
    expect(taps, 1);

    await tester.pumpWidget(
      host(const KDestructiveButton(onPressed: null, child: Text('Del'))),
    );
    await tester.tap(find.text('Del'));
    expect(taps, 1);
    expect(
      tester.getSemantics(find.byType(FilledButton)),
      isSemantics(isButton: true, isEnabled: false, label: 'Del'),
    );
  });

  testWidgets('working stays red', (tester) async {
    var taps = 0;
    Widget button(bool busy) => host(
      Center(
        child: KDestructiveButton(
          busy: busy,
          onPressed: () => taps++,
          child: const Text('Delete all'),
        ),
      ),
      reduceMotion: true,
    );
    await tester.pumpWidget(button(false));
    final size = tester.getSize(find.byType(FilledButton));
    await tester.pumpWidget(button(true));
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
      Theme.of(tester.element(find.byType(KDestructiveButton)))
          .colorScheme
          .error,
    );
    await tester.tap(find.byType(FilledButton), warnIfMissed: false);
    expect(taps, 0);
  });
}
