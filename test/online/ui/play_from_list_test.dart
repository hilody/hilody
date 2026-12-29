import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';

import 'online_ui_support.dart';
import 'results_test_support.dart';

Future<FakePlay> _open(
  WidgetTester tester, {
  OnlinePlayResult result = OnlinePlayResult.played,
  Map<String, TrackId> upserted = const {},
}) async {
  final play = FakePlay()
    ..result = result
    ..upserted = upserted;
  await pumpOnline(
    tester,
    location: resultsLocation,
    search: FakeSearch(resultsOf(rows: 6), searchKey),
    overrides: resultsOverrides(play),
  );
  return play;
}

void main() {
  testWidgets('a row plays the page from that row, top card first', (
    tester,
  ) async {
    final play = await _open(tester);
    await tester.tap(find.text('Shape of You 3'));
    await tester.pumpAndSettle();
    final call = play.calls.single;
    expect(call.installId, sourceId);
    expect(call.source, 'Audius');
    expect(call.cards.map((c) => c.id), [
      'top',
      // "Tất cả" lists five of the six songs: only those are queued.
      for (var i = 0; i < 5; i++) 's$i',
    ]);
    // The top card is the first of the queue, so row 3 is at 4.
    expect(call.tapped, 4);
    // A search list is the plugin's, not an album's.
    expect(call.page, isNull);
  });

  testWidgets('the top card Phát plays from the top', (tester) async {
    final play = await _open(tester);
    await tester.tap(find.text('Phát'));
    await tester.pumpAndSettle();
    expect(play.calls.single.tapped, 0);
  });

  testWidgets('a refused or failed play says so', (tester) async {
    for (final result in [OnlinePlayResult.refused, OnlinePlayResult.failed]) {
      final play = await _open(tester, result: result);
      await tester.tap(find.text('Starboy 2'));
      await tester.pumpAndSettle();
      expect(play.calls, hasLength(1));
      expect(find.text('Không phát được'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a played row is remembered for the playing mark', (
    tester,
  ) async {
    final play = await _open(tester, upserted: {'s2': const TrackId(5)});
    await tester.tap(find.text('Starboy 2'));
    await tester.pumpAndSettle();
    expect(play.calls, hasLength(1));
    expect(find.text('Không phát được'), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.text('Starboy 2')),
    );
    expect(container.read(playedIdsProvider(const SearchListKey(searchKey))), {
      's2': const TrackId(5),
    });
  });

  testWidgets('an id in the top card and the list counts once, first wins', (
    tester,
  ) async {
    final play = FakePlay();
    final base = resultsOf(rows: 2);
    final view = SearchResults(
      sections: [
        base.sections[0],
        PageSection(
          title: 'Tracks',
          layout: SectionLayout.list,
          cards: [topSong, ...songs(2)],
        ),
      ],
      pagingSection: 1,
      rowsLoaded: 3,
    );
    await pumpOnline(
      tester,
      location: resultsLocation,
      search: FakeSearch(view, searchKey),
      overrides: resultsOverrides(play),
    );
    // The top card's song is not listed again under it.
    await tester.tap(find.text('Blinding Lights'));
    await tester.pumpAndSettle();
    expect(play.calls.single.cards.map((c) => c.id), ['top', 's0', 's1']);
    expect(play.calls.single.tapped, 0);
  });
}
