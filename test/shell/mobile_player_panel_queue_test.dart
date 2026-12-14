import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/ui/queue/queue_row.dart';
import 'package:kanaru/src/screens/now_playing/ui/queue_panel.dart';

import '../support/async_settle.dart';
import '../support/icon_button_finders.dart';
import 'support/player_panel_harness.dart';

Future<void> openQueue(WidgetTester tester) async {
  await tester.ensureVisible(byQueueTile());
  await tester.pump();
  await tester.tap(byQueueTile());
  await settlePanel(tester);
  await settleIo(tester);
  expect(panelState(tester).value, 2);
  expect(find.byType(QueuePanel), findsOneWidget);
}

void main() {
  testWidgets(
    'Queue tile opens the list and Back descends one step at a time',
    (tester) async {
      await pumpPlayerPanel(tester);
      await openNowPlaying(tester);
      await openQueue(tester);
      for (final target in [1, 0]) {
        await tester.binding.handlePopRoute();
        await settlePanel(tester);
        expect(panelState(tester).value, target);
      }
    },
  );
  testWidgets('pulling the first row down returns to Now Playing', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    await openNowPlaying(tester);
    await openQueue(tester);
    await tester.drag(find.byType(QueueRow).first, const Offset(0, 160));
    await settlePanel(tester);
    expect(panelState(tester).value, 1);
  });
}
