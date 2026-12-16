import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  Widget reveal(double room, {bool open = true, bool still = false}) => host(
    Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 40 + room,
        child: KInlineReveal(
          open: open,
          buttonWidth: 40,
          minWidth: 48,
          width: 84,
          button: const Text('Tap'),
          child: const Text('Slide'),
        ),
      ),
    ),
    reduceMotion: still,
  );

  testWidgets('shrinks to its minimum then leaves only the button', (
    tester,
  ) async {
    for (final room in [120.0, 60.0, 48.0]) {
      await tester.pumpWidget(reveal(room));
      expect(tester.getSize(find.text('Slide')).width, room.clamp(48, 84));
      expect(tester.getTopLeft(find.text('Tap')).dx, 0);
    }
    await tester.pumpWidget(reveal(47));
    expect(find.text('Slide'), findsNothing);
    expect(find.text('Tap'), findsOneWidget);
  });

  testWidgets('reduced motion shows and removes the control in one frame', (
    tester,
  ) async {
    for (final open in [false, true, false]) {
      await tester.pumpWidget(reveal(84, open: open, still: true));
      expect(find.text('Slide'), open ? findsOneWidget : findsNothing);
    }
  });
}
