import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/ui/saved_queues/saved_queue_hero.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../../../support/real_player_blocked_support.dart';
import 'support/fake_saved_queue_store.dart';
import 'support/saved_queue_harness.dart';

final _saved = DateTime(2026, 11, 21, 21, 17).millisecondsSinceEpoch;

/// A saved queue made only of songs of a removed plugin, pages and rows over
/// the real player that is already playing files: pressing play must leave
/// that queue alone and must not announce a play that did not happen.
Future<(SavedQueueHarness, RunningQueue)> _pump(
  WidgetTester t, {
  required String start,
}) async {
  // The online songs are the first rows of a fresh database: ids 1..3.
  const online = [1, 2, 3];
  final queue = savedQueue(
    'a',
    savedAt: _saved,
    ids: online,
    remote: online.toSet(),
  );
  final commands = RealPlayerCommands();
  final h = await pumpSavedQueues(
    t,
    store: FakeSavedQueueStore([queue]),
    start: start,
    playback: commands,
    overrides: removedPluginOverrides(),
  );
  commands.bind(h.container);
  final world = (await t.runAsync(
    () => BlockedWorld.seed(h.container.read(appDatabaseProvider)),
  ))!;
  expect(world.online.map((id) => id.value), online);
  final running = await RunningQueue.start(t, h.container, world.files);
  return (h, running);
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('vi');
  });

  testWidgets('the ▶ of a queue row keeps the running queue', (t) async {
    final (h, running) = await _pump(t, start: '/playlists/queues');
    await t.tap(byAnyIconButton(l10nOf(t).savedQueuePlayRow));
    await running.settle(t);
    running.expectKept();
    expect(find.textContaining('Đang phát hàng đợi'), findsNothing);
    expect(h.store.touched, ['a'], reason: 'moved up all the same');
  });

  testWidgets('the ▶ of the queue page keeps the running queue', (t) async {
    final (_, running) = await _pump(t, start: '/playlists/queues/a');
    await t.tap(
      find.descendant(
        of: find.byType(SavedQueueHero),
        matching: find.byType(FilledButton),
      ),
    );
    await running.settle(t);
    running.expectKept();
    expect(find.textContaining('Đang phát hàng đợi'), findsNothing);
  });

  testWidgets('the shuffle of the queue page keeps the running queue', (
    t,
  ) async {
    final (_, running) = await _pump(t, start: '/playlists/queues/a');
    await t.tap(
      find.descendant(
        of: find.byType(SavedQueueHero),
        matching: find.byType(IconButton),
      ),
    );
    await running.settle(t);
    running.expectKept();
    expect(find.textContaining('Đang phát hàng đợi'), findsNothing);
  });
}
