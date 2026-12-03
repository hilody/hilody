import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/ui/play_pause_button.dart';

import '../../../playback/support/ui_host.dart';

/// What a tap or a drag next to the play disc does, on a screen whose seek
/// band sits right above it (duration already loaded).
///
/// - A tap 10 to 25 dp above the disc plays / pauses and never seeks.
/// - A tap 35 dp above the disc (inside the wave zone) seeks and does not
///   toggle playback.
/// - A drag that starts in the strip above the disc still scrubs.
Future<void> checkPlayStrip(WidgetTester tester, UiHost host) async {
  final disc = tester.getRect(find.byType(PlayPauseButton)).topCenter;
  Iterable<String> seeks() =>
      host.h.engine.commands.where((c) => c.startsWith('seek:'));
  Iterable<String> toggles() =>
      host.h.engine.commands.where((c) => c == 'play' || c == 'pause');

  Future<void> tapAbove(double dp) async {
    host.h.engine.commands.clear();
    await tester.runAsync(() async {
      await tester.tapAt(disc - Offset(0, dp));
      await host.h.settle();
    });
    await tester.pump();
  }

  for (final above in [10.0, 25.0]) {
    await tapAbove(above);
    expect(seeks(), isEmpty, reason: 'tap $above dp above the disc');
    expect(toggles(), isNotEmpty, reason: 'tap $above dp above the disc');
  }

  await tapAbove(35);
  expect(seeks(), isNotEmpty, reason: 'tap 35 dp above the disc seeks');
  expect(toggles(), isEmpty, reason: 'tap 35 dp above the disc');

  host.h.engine.commands.clear();
  final g = await tester.startGesture(disc - const Offset(0, 15));
  await g.moveBy(const Offset(40, 0));
  await g.moveBy(const Offset(40, 0));
  await tester.pump();
  await tester.runAsync(() async {
    await g.up();
    await host.h.settle();
  });
  await tester.pumpAndSettle();
  expect(seeks(), isNotEmpty, reason: 'a drag from the strip scrubs');
  expect(toggles(), isEmpty, reason: 'a drag from the strip does not toggle');
}
