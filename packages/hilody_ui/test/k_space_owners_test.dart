import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_icon_button_scope.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

/// A focused tab is a choice: Space picks it, so the shell must not take it
/// for play / pause.
void main() {
  testWidgets('Space belongs to a focused sub tab', (tester) async {
    useWindow(tester, const Size(1300, 800));
    await tester.pumpWidget(
      host(
        KSubTabBar(
          labels: const ['One', 'Two'],
          icons: const [KIcons.heart, KIcons.heart],
          selectedIndex: 0,
          onSelected: (_) {},
        ),
      ),
    );
    final target = find.descendant(
      of: find.byType(InkWell).last,
      matching: find.byType(Icon),
    );
    Focus.of(tester.element(target)).requestFocus();
    await tester.pump();
    expect(primaryFocusInsideKIconButton(), isTrue);
  });
}
