import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_host.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../playback/support/ui_host.dart';
import '../../support/async_settle.dart';

/// The playing row never settles: a second of frames instead.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('a swipe on the bar of the Queue sheet leaves the sheet where it '
      'is; down clears the selection', (tester) async {
    final host = await pumpWithPlayer(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showKSheet<void>(
            context,
            fixedHeight: true,
            maxHeightFraction: 1,
            builder: (_) => const QueuePanel(host: QueueHost.sheet),
          ),
          child: const Text('open'),
        ),
      ),
      routes: <RouteBase>[],
    );
    await tester.tap(find.text('open'));
    await _frames(tester);
    await settleIo(tester);
    final selection = host.container.read(librarySelectionProvider.notifier);
    selection.addRange(host.h.tracks.take(3));
    await _frames(tester);

    final count = find.descendant(
      of: find.byType(KSelectionPanel),
      matching: find.text('3 songs'),
    );
    final sheet = tester.getRect(find.byType(BottomSheet));
    for (final by in [const Offset(0, -150), const Offset(0, 400)]) {
      final finger = await tester.startGesture(tester.getCenter(count));
      await finger.moveBy(by.scale(1, 0.1));
      await finger.moveBy(by.scale(1, 0.9));
      await tester.pump();
      expect(tester.getRect(find.byType(BottomSheet)), sheet);
      await finger.up();
      await _frames(tester);
    }
    expect(host.container.read(librarySelectionProvider).ids, isEmpty);
    expect(tester.getRect(find.byType(BottomSheet)), sheet);
    expect(find.text('Deselected 3 songs'), findsWidgets);
    await tester.pump(const Duration(seconds: 5));
  });
}
