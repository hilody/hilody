import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart' show KMediaCard;
import 'package:material_ui/material_ui.dart'
    show Color, Brightness, CustomScrollView;
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/browse/tab_state.dart' show TabFailed;
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart'
    show PagingFailed, PagingLoading;

import 'source_page_support.dart';

void main() {
  testWidgets('a ranked flat list numbers its rows', (tester) async {
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(4), ranked: true)),
      height: 2000,
    );
    for (final n in ['1', '2', '3', '4']) {
      expect(find.text(n), findsOneWidget);
    }
    final cards = tester.widgetList<KMediaCard>(find.byType(KMediaCard));
    expect(cards.map((c) => c.position), [1, 2, 3, 4]);
    expect(cards.map((c) => c.ranked), everyElement(isTrue));
    expect(cards.map((c) => c.positionMax), everyElement(4));
  });

  testWidgets('an unranked flat list has no numbers', (tester) async {
    await pumpTab(tester, readyPage(loadedFlat(songs(4))), height: 2000);
    for (final n in ['1', '2', '3', '4']) {
      expect(find.text(n), findsNothing);
    }
    expect(find.byType(OnlineCardRow), findsNWidgets(4));
  });

  testWidgets('a song and an album of one id have two row keys', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(
        loadedFlat(const [
          OnlineCard(kind: OnlineCardKind.track, id: '1', title: 'Song'),
          OnlineCard(kind: OnlineCardKind.album, id: '1', title: 'Album'),
        ]),
      ),
      height: 2000,
    );
    final keys = tester
        .widgetList<OnlineCardRow>(find.byType(OnlineCardRow))
        .map((r) => r.key)
        .toSet();
    expect(keys, hasLength(2));
  });

  testWidgets('a list of playlists is a grid of cards', (tester) async {
    await pumpTab(
      tester,
      readyPage(loadedFlat([playlistCard, albumCard, artistCard])),
    );
    expect(find.byType(OnlineCardTile), findsNWidgets(3));
    expect(find.byType(OnlineCardRow), findsNothing);
    expect(find.text('Hết danh sách'), findsOneWidget);
  });

  for (final (width, columns) in [(412.0, 2), (720.0, 4)]) {
    testWidgets('the card grid has $columns columns at $width wide', (
      tester,
    ) async {
      await pumpTab(
        tester,
        readyPage(loadedFlat(List.filled(8, playlistCard))),
        width: width,
        height: 2000,
      );
      final tiles = find.byType(OnlineCardTile);
      expect(tiles, findsNWidgets(8));
      final top = tester.getTopLeft(tiles.first).dy;
      final firstRow = [
        for (var i = 0; i < 8; i++)
          if (tester.getTopLeft(tiles.at(i)).dy == top) i,
      ];
      expect(firstRow.length, columns);
    });
  }

  testWidgets('the bar counts the songs', (tester) async {
    await pumpTab(tester, readyPage(loadedFlat(songs(3))));
    expect(find.text('3 bài'), findsOneWidget);
  });

  testWidgets('the bar says N+ while pages remain', (tester) async {
    await pumpTab(tester, readyPage(loadedFlat(songs(20), next: 'p2')));
    expect(find.text('20+ bài'), findsOneWidget);
    expect(find.text('20 bài'), findsNothing);
  });

  testWidgets('a single song with more pages says 1+', (tester) async {
    await pumpTab(tester, readyPage(loadedFlat(songs(1), next: 'p2')));
    expect(find.text('1+ bài'), findsOneWidget);
    expect(find.text('1 bài'), findsNothing);
  });

  testWidgets('an ended list of 120 shows the exact count', (tester) async {
    await pumpTab(tester, readyPage(loadedFlat(songs(120))));
    expect(find.text('120 bài'), findsOneWidget);
    expect(find.textContaining('+'), findsNothing);
  });

  testWidgets('the N+ count grows as pages load, then turns exact', (
    tester,
  ) async {
    final page = await pumpTab(
      tester,
      readyPage(loadedFlat(songs(20), next: 'p2')),
      height: 2000,
    );
    expect(find.text('20+ bài'), findsOneWidget);
    page.emit(loadedFlat(songs(40), next: 'p3'));
    await tester.pump();
    expect(find.text('40+ bài'), findsOneWidget);
    page.emit(loadedFlat(songs(45)));
    await tester.pump();
    expect(find.text('45 bài'), findsOneWidget);
  });

  testWidgets('the footer loads more while a next page exists', (tester) async {
    await pumpTab(
      tester,
      readyPage(
        loadedFlat(songs(3), next: 'p2', paging: const PagingLoading()),
      ),
    );
    expect(find.text('Đang tải thêm…'), findsOneWidget);
    expect(find.text('Hết danh sách'), findsNothing);
  });

  testWidgets('the end of the list says so', (tester) async {
    await pumpTab(tester, readyPage(loadedFlat(songs(3))));
    expect(find.text('Hết danh sách'), findsOneWidget);
    expect(find.text('Đang tải thêm…'), findsNothing);
  });

  testWidgets('reaching the end asks for the next page', (tester) async {
    final page = await pumpTab(
      tester,
      readyPage(loadedFlat(songs(40), next: 'p2')),
    );
    final before = page.loadMores;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pump();
    expect(page.loadMores, greaterThan(before));
  });

  testWidgets('a failed page keeps the rows and offers a retry', (
    tester,
  ) async {
    final page = await pumpTab(
      tester,
      readyPage(
        loadedFlat(
          songs(3),
          next: 'p2',
          paging: const PagingFailed(OnlineFailure(OnlineFailureKind.server)),
        ),
      ),
    );
    expect(find.byType(OnlineCardRow), findsNWidgets(3));
    expect(find.text('Không tải được trang tiếp theo.'), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    expect(page.retries, 1);
  });

  for (final (n, count) in [
    (1, '1 bài'),
    (200, '200 bài'),
    (1000, '1.000 bài'),
  ]) {
    testWidgets('$n rows: first row, last row, footer and bar', (tester) async {
      await pumpTab(tester, readyPage(loadedFlat(songs(n), ranked: true)));
      expect(tester.takeException(), isNull);
      expect(find.text('Blinding Lights 0'), findsOneWidget);
      expect(find.text(count), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -9e6));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final lastTitle = songs(n).last.title;
      expect(find.text(lastTitle), findsOneWidget);
      expect(find.text('$n'), findsOneWidget);
      expect(find.text('Hết danh sách'), findsOneWidget);
      // The head of the list, bar included, scrolled away.
      expect(find.text('Blinding Lights 0'), findsNWidgets(n == 1 ? 1 : 0));
    });
  }

  testWidgets('a cover-coloured theme lays out rows and footer', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(5), ranked: true)),
      seed: const Color(0xFFB3261E),
      brightness: Brightness.dark,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(OnlineCardRow), findsNWidgets(5));
    expect(find.text('Hết danh sách'), findsOneWidget);
  });

  testWidgets('no row yet but a next page: the footer pages on', (
    tester,
  ) async {
    final page = await pumpTab(
      tester,
      readyPage(
        loadedFlat(const [], next: 'p2', paging: const PagingLoading()),
      ),
    );
    expect(find.text('Tab này chưa có nội dung.'), findsNothing);
    expect(find.text('Đang tải thêm…'), findsOneWidget);
    expect(page.loadMoreTabs, contains(0));
  });

  testWidgets('the bar counts tracks, not the cards of a mixed list', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(loadedFlat([...songs(3), albumCard, artistCard])),
      height: 2000,
    );
    expect(find.text('3 bài'), findsOneWidget);
  });

  group('a TabPage that is not the selected tab', () {
    testWidgets('does not page when it scrolls to its end', (tester) async {
      final page = await pumpTab(
        tester,
        twoTabPage(loadedFlat(songs(3)), loadedFlat(songs(40), next: 'p2')),
        index: 1,
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
      await tester.pump();
      expect(page.loadMores, 0);
    });

    testWidgets('the selected one pages its own tab', (tester) async {
      final page = await pumpTab(
        tester,
        twoTabPage(
          loadedFlat(songs(3)),
          loadedFlat(songs(40), next: 'p2'),
          selected: 1,
        ),
        index: 1,
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
      await tester.pump();
      expect(page.loadMoreTabs, isNotEmpty);
      expect(page.loadMoreTabs.toSet(), {1});
    });

    testWidgets('its Thử lại retries itself', (tester) async {
      final page = await pumpTab(
        tester,
        twoTabPage(
          loadedFlat(songs(3)),
          const TabFailed(OnlineFailure(OnlineFailureKind.server)),
        ),
        index: 1,
      );
      await tester.tap(find.text('Thử lại'));
      expect(page.retryTabs, [1]);
    });
  });
}
