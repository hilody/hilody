import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/ui/browse/group_play.dart';
import 'package:hilody/src/library/ui/collections/genre_tile.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/library/domain/browse/list_view_prefs.dart';
import 'package:hilody/src/library/ui/menus/more_button.dart';
import 'package:hilody/src/library/state/browse/list_prefs_providers.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../support/async_settle.dart';
import '../../support/fake_playback_commands.dart';
import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';
import '../../support/icon_button_finders.dart';
import '../../support/row_fill_finders.dart';

Future<LibraryHarness> _pump(
  WidgetTester tester, {
  double width = 390,
  FakePlaybackCommands? playback,
}) async {
  final h = await pumpLibrary(
    tester,
    playback: playback,
    initial: '/library/genres',
    width: width,
    height: width > 1000 ? 800 : 844,
  );
  for (final (genre, n) in [('Rock', 3), ('Indie', 1), ('Jazz', 2)]) {
    for (var i = 0; i < n; i++) {
      await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: '$genre/$i.flac',
        title: '$genre $i',
        genre: genre,
      );
    }
  }
  await addLibraryTrack(h.db, source: h.sourceId, locator: 'none.flac');
  await h.settle(tester);
  return h;
}

void main() {
  const longGenre = 'Nhạc trữ tình quê hương miền Nam thập niên bảy mươi';
  for (final (width, scale) in [
    (400.0, 1.0),
    (400.0, 2.0),
    (1400.0, 1.0),
    (1400.0, 2.0),
  ]) {
    testWidgets('grid tiles fit at width $width, text scale $scale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final h = await _pump(tester, width: width);
      await addLibraryTrack(
        h.db,
        source: h.sourceId,
        locator: 'long.flac',
        title: 'Long',
        genre: longGenre,
      );
      await h.settle(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(KColorTile), findsNWidgets(4));
      expect(find.text(longGenre), findsOneWidget);
      expect(find.text('Rock'), findsOneWidget);
      await unmountApp(tester);
    });
  }

  testWidgets('genres are coloured tiles in name order with song counts', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('3 genres'), findsOneWidget);
    final names = [
      for (final t in tester.widgetList<KColorTile>(find.byType(KColorTile)))
        t.title,
    ];
    expect(names, ['Indie', 'Jazz', 'Rock']);
    expect(find.text('3 songs'), findsOneWidget);
    expect(find.text('1 song'), findsOneWidget);
    expect(find.byType(KMediaCard), findsNothing);
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('sorted by song count, most first', (tester) async {
    final h = await _pump(tester);
    await h.container
        .read(libraryListViewsProvider.notifier)
        .setSort(
          BrowseList.genres,
          SortOrder.by(SortCriterion.trackCount, descending: true),
        );
    await tester.pump();
    final names = [
      for (final t in tester.widgetList<KColorTile>(find.byType(KColorTile)))
        t.title,
    ];
    expect(names, ['Rock', 'Jazz', 'Indie']);
    await unmountApp(tester);
  });

  testWidgets('a tap pushes the genre location', (tester) async {
    final h = await _pump(tester);
    await tester.tap(find.text('Jazz'));
    await tester.pump();
    expect(h.location, '/library/genres/${encodeKey(groupKey('Jazz'))}');
    await unmountApp(tester);
  });

  testWidgets('the grid has more columns on a wide window', (tester) async {
    await _pump(tester, width: 1280);
    final tiles = find.byType(KColorTile);
    final top = tester.getTopLeft(tiles.first).dy;
    expect(tester.getTopLeft(tiles.at(2)).dy, top);
    await unmountApp(tester);
  });

  testWidgets('the list view shows rows with a play button', (tester) async {
    final h = await _pump(tester);
    await h.container
        .read(libraryListViewsProvider.notifier)
        .setView(BrowseList.genres, CollectionView.list);
    await tester.pump();
    expect(find.byType(KColorTile), findsNothing);
    final rows = tester.widgetList<KMediaCard>(find.byType(KMediaCard));
    expect([for (final r in rows) r.title], ['Indie', 'Jazz', 'Rock']);
    expect(rows.every((r) => r.onAction != null), isTrue);
    await tester.tap(find.text('Jazz'));
    await tester.pump();
    expect(h.location, '/library/genres/${encodeKey(groupKey('Jazz'))}');
    await unmountApp(tester);
  });

  testWidgets('genre list rows paint the neutral row fill', (tester) async {
    final h = await _pump(tester);
    await h.container
        .read(libraryListViewsProvider.notifier)
        .setView(BrowseList.genres, CollectionView.list);
    await tester.pump();
    expectRowFilled(tester, within: find.byType(GenreTile));
    await unmountApp(tester);
  });

  testWidgets('play on a row sends the genre like its page does', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final h = await _pump(tester, playback: playback);
    await h.container
        .read(libraryListViewsProvider.notifier)
        .setView(BrowseList.genres, CollectionView.list);
    await tester.pump();
    expect(playback.calls, isEmpty);
    await tester.tap(byIconButton('Play').at(1)); // Jazz
    await pumpUntil(
      tester,
      () => playback.calls.isNotEmpty,
      what: 'play request',
    );
    await settleIo(tester, rounds: 1); // a duplicate play would land here
    final call = playback.calls.single as PlayTracksCall;
    expect(call.context, genrePlayContext(groupKey('Jazz'), 'Jazz'));
    expect(call.context.kind, PlayContextKind.genre);
    // Same ids, same order as the genre page's Play reads.
    final expected = await songIds(
      h.db,
      SongScope.genre(groupKey('Jazz')),
      defaultSortOf(BrowseList.detailSongs),
      '',
    );
    expect(call.tracks, expected);
    await unmountApp(tester);
  });

  testWidgets('play on a row follows the sort chosen on the genre page', (
    tester,
  ) async {
    final playback = FakePlaybackCommands();
    final h = await _pump(tester, playback: playback);
    await h.container
        .read(libraryListViewsProvider.notifier)
        .setView(BrowseList.genres, CollectionView.list);
    await h.container.read(detailSortOverridesProvider.notifier).set((
      list: BrowseList.detailSongs,
      item: genreDetailItem(groupKey('Jazz')),
    ), SortOrder.by(SortCriterion.title, descending: true));
    await tester.pump();
    expect(playback.calls, isEmpty);
    await tester.tap(byIconButton('Play').at(1)); // Jazz
    await pumpUntil(
      tester,
      () => playback.calls.isNotEmpty,
      what: 'play request',
    );
    await settleIo(tester, rounds: 1); // a duplicate play would land here
    final call = playback.calls.single as PlayTracksCall;
    final scope = SongScope.genre(groupKey('Jazz'));
    final ascending = await songIds(
      h.db,
      scope,
      SortOrder.by(SortCriterion.title),
      '',
    );
    expect(call.tracks, ascending.reversed.toList());
    await unmountApp(tester);
  });

  testWidgets('list rows: shared extent, zero gutter, menu is the genre menu', (
    tester,
  ) async {
    final h = await _pump(tester);
    await h.container
        .read(libraryListViewsProvider.notifier)
        .setView(BrowseList.genres, CollectionView.list);
    await tester.pump();
    final list = tester.widget<SliverFixedExtentList>(
      find.byType(SliverFixedExtentList),
    );
    expect(list.itemExtent, KMediaCard.extentOf(TextScaler.noScaling));
    final pad = tester.widget<SliverPadding>(
      find.ancestor(
        of: find.byType(SliverFixedExtentList),
        matching: find.byType(SliverPadding),
      ),
    );
    expect(pad.padding, EdgeInsets.zero);
    await tester.tap(find.byType(LibraryMoreButton).first);
    await tester.pumpAndSettle();
    expect(find.text('Go to'), findsOneWidget);
    expect(find.text('Copy genre name'), findsOneWidget);
    expect(find.text('Copy language name'), findsNothing);
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });
}
