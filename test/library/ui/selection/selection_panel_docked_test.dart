import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/selection/selection_bar.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../support/detail_fixture.dart';
import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'selection_support.dart';

/// The panel as the mobile dock hosts it: 16 from each side.
Widget _dockSlot({required bool docked}) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 16),
  child: LibrarySelectionBar(docked: docked),
);

const _tooltips = [
  'Clear selection',
  'Play all selected',
  'Edit info · Coming soon',
  'Add to playlist…',
  'Options for the selection',
  'Select all songs on this screen',
  'Show the selected songs',
];

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('on a 320 screen the docked header shows every button, '
        'text ${(scale * 100).round()} %', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final h = await pumpLibrary(
        tester,
        initial: '/library/songs',
        width: 320,
        selectionBar: _dockSlot(docked: true),
      );
      await addAlbum(h, 'Album 1', 'Artist 1', year: 2001);
      await h.settle(tester);
      h.selection.addRange((await allIds(h)).take(2));
      await h.settle(tester);
      expect(tester.takeException(), isNull);
      final panel = tester.getRect(find.byType(KSelectionPanel));
      expect(panel.width, 320 - 2 * 16);
      for (final tooltip in _tooltips) {
        final button = tester.getRect(byIconButton(tooltip));
        expect(button.left, greaterThanOrEqualTo(panel.left), reason: tooltip);
        expect(button.right, lessThanOrEqualTo(panel.right), reason: tooltip);
        expect(button.width, greaterThan(0), reason: tooltip);
      }
      expect(_tooltips, hasLength(7));
      expect(find.text('2 songs'), findsOneWidget);
      await unmountApp(tester);
    });
  }

  for (final docked in [true, false]) {
    testWidgets(
      docked
          ? 'docked: the soft shared block look'
          : 'not docked (queue sheet): no shared block',
      (tester) async {
        final h = await pumpLibrary(
          tester,
          initial: '/library/songs',
          selectionBar: _dockSlot(docked: docked),
        );
        await addAlbum(h, 'Album 1', 'Artist 1', year: 2001);
        await h.settle(tester);
        h.selection.addRange((await allIds(h)).take(1));
        await h.settle(tester);
        expect(find.byType(KSelectionPanel), findsOneWidget);
        expect(
          find.byType(KFloatingBlock),
          docked ? findsOneWidget : findsNothing,
        );
        await unmountApp(tester);
      },
    );
  }
}
