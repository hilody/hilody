import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'support/wide_dock_support.dart';

final _panel = find.byType(KSelectionPanel);
final _count = find.descendant(of: _panel, matching: find.text('3 songs'));

void main() {
  for (final folded in [false, true]) {
    testWidgets('a swipe down on the ${folded ? 'folded' : 'whole'} dock: the '
        'dock keeps its height until the selection is gone', (tester) async {
      setView(tester, const Size(400, 800));
      final c = await pumpStatefulShell(tester, width: 400, height: 800);
      c
          .read(librarySelectionProvider.notifier)
          .addRange(await addThreeSongs(c));
      await tester.pumpAndSettle();
      if (folded) {
        // The finger is on the page: this scrolls it down.
        await tester.dragFrom(const Offset(200, 300), const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(tester.getSize(_panel).height, 44);
      }
      Size dock() => tester.getSize(find.byType(MobileDock));
      final height = dock();
      final padding = pageState(tester).bottomInset;
      final top = tester.getRect(_panel).top;

      final finger = await tester.startGesture(tester.getCenter(_count));
      await finger.moveBy(const Offset(0, 20));
      await finger.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(tester.getRect(_panel).top, top + 60);
      expect(dock(), height);
      expect(pageState(tester).bottomInset, padding);

      await finger.up();
      while (c.read(librarySelectionProvider).ids.isNotEmpty) {
        expect(dock(), height);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(_panel, findsNothing);
      expect(dock().height, lessThan(height.height));
      expect(find.text('Deselected 3 songs'), findsOneWidget);
      await unmountApp(tester);
    });
  }
}
