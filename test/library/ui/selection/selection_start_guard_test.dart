import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/selection/selection_bar.dart';

import '../../../support/icon_button_finders.dart';
import '../../../support/real_player_blocked_support.dart';
import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'selection_support.dart';

/// Songs of a removed plugin selected, over the real player that is already
/// playing files: the ▶ of the selection panel must leave that queue alone.
void main() {
  testWidgets('the ▶ of the selection panel keeps the running queue', (
    tester,
  ) async {
    final commands = RealPlayerCommands();
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      playback: commands,
      selectionBar: const LibrarySelectionBar(),
      overrides: removedPluginOverrides(),
    );
    commands.bind(h.container);
    final world = (await tester.runAsync(() => BlockedWorld.seed(h.db)))!;
    final running = await RunningQueue.start(tester, h.container, world.files);

    h.selection.addRange(world.online);
    await pumpSummary(tester, h);
    await tester.tap(byIconButton('Play all selected'));
    await running.settle(tester);

    running.expectKept();
    await unmountApp(tester);
  });
}
