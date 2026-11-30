import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/state/browse/song_list_providers.dart';
import 'package:kanaru/src/library/ui/history/history_hero.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import '../../history/state/fake_history_store.dart';
import '../menus/menu_pump.dart';
import 'history_page_harness.dart';

/// A store whose "all played" read waits for the test.
class _HeldStore extends FakeHistoryStore {
  final release = Completer<List<TrackId>>();
  int reads = 0;

  @override
  Future<List<TrackId>> playedTracksNewestFirst() {
    reads++;
    return release.future;
  }
}

void main() {
  Future<HistoryHarness> pump(WidgetTester tester, _HeldStore store) =>
      pumpHistoryPage(
        tester,
        store: store,
        overrides: [
          trackRowLoaderProvider.overrideWithValue(
            (ids) async => [for (final id in ids) info(id.value)],
          ),
        ],
        byYear: {
          2026: playsOverDays([2]),
        },
      );

  Finder playButton(WidgetTester tester) => find.descendant(
    of: find.byType(HistoryHero),
    matching: find.text(l10nOf(tester).libraryPlay),
  );

  testWidgets('a read that fails shows the failure on the page', (
    tester,
  ) async {
    final store = _HeldStore();
    await pump(tester, store);
    await tester.tap(playButton(tester));
    await tester.pump();
    store.release.completeError(StateError('read failed'));
    await pumpMenu(tester);
    expect(find.text(l10nOf(tester).historyPlayFailed), findsOneWidget);
  });

  testWidgets('a second press while the first is served is ignored', (
    tester,
  ) async {
    final store = _HeldStore();
    final h = await pump(tester, store);
    await tester.tap(playButton(tester));
    await tester.pump();
    await tester.tap(playButton(tester), warnIfMissed: false);
    await tester.pump();
    expect(store.reads, 1);
    store.release.complete([const TrackId(1)]);
    await pumpMenu(tester);
    expect(store.reads, 1);
    expect(h.playback.calls, hasLength(1));
  });
}
