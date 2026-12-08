import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/list_view_prefs.dart';
import 'package:kanaru/src/library/domain/library_tabs.dart';
import 'package:kanaru/src/library/state/browse/list_prefs_providers.dart';
import 'package:kanaru/src/ai/ui/track_row.dart';
import 'package:kanaru/src/library/data/browse/album_artist_queries.dart';
import 'package:kanaru/src/library/domain/browse/browse_items.dart';
import 'package:kanaru/src/library/ui/collections/album_tile.dart';
import 'package:kanaru/src/library/ui/history/history_locations.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/library/ui/selection/selection_row.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:flutter/widgets.dart'
    show Center, Column, MainAxisSize, SizedBox;

import 'package:kanaru_ui/kanaru_ui.dart' show KMediaCard;

import '../../test/support/icon_button_finders.dart' show byIconButton;
import 'library_rows_rig.dart';
import 'library_rows_scroll.dart';

/// Opens the page of the fixture album [rowsAlbumTitle] and waits for its rows.
Future<void> openRowsAlbum(RowsRig r) async {
  final db = r.container.read(appDatabaseProvider);
  final albums = await albumSummaries(db);
  final AlbumSummary album = albums.firstWhere(
    (a) => a.title == rowsAlbumTitle,
  );
  expect(album.maxTrackNo, 101, reason: 'the largest tag number of the album');
  await r.go(LibraryLocations.album(AlbumKey.decode(album.key)!));
  await r.app.pumpUntil(
    () => r.rowText(rowsAlbumTracks.first).evaluate().isNotEmpty,
    what: 'the album page rows',
  );
}

/// Album page: number badges, empty third line, the same at 200 % text, and
/// while selecting (the selected row hides its number).
Future<void> albumPageStates(RowsRig r) async {
  await openRowsAlbum(r);
  Future<void> expectRows() async {
    for (final (i, title) in rowsAlbumTracks.indexed) {
      final card = await r.read(title);
      expect(card.line2, 'Kanaru Fixture', reason: '$title line 2');
      expect(card.line3, isNull, reason: '$title line 3 is empty');
      expect(card.positionMax, 101, reason: '$title column width');
      // The track without a number counts as numbered (0) and has no badge.
      expect(card.position, const [1, 2, 101, 0][i], reason: '$title number');
      expect(await r.badge(title), i != 3, reason: '$title badge');
    }
  }

  await expectRows();
  final first = rowsAlbumTracks.first;
  await r.ensure(first);
  final height100 = r.heightOf(first);
  expect(r.scaleOf(first), closeTo(1.0, 0.01), reason: 'pinned start');
  await r.scrollTop();
  await r.shot('album');
  await r.textScale200();
  await expectRows();
  await r.ensure(first);
  expect(r.scaleOf(first), closeTo(2.0, 0.01), reason: 'the 2.0 cap');
  expect(r.heightOf(first), greaterThan(height100), reason: 'rows are taller');
  await r.scrollTop();
  await r.shot('album-200');
  await r.resetTextScale();
  await r.ensure(first);
  expect(r.scaleOf(first), closeTo(1.0, 0.01), reason: 'scale is back');
  expect(r.heightOf(first), height100, reason: 'row height is back');

  r.selection.toggle(r.ids['IT Row Album 2']!);
  await r.settle();
  expect(await r.badge('IT Row Album 1'), isTrue, reason: 'others keep theirs');
  expect(await r.badge('IT Row Album 101'), isTrue);
  expect((await r.read('IT Row Album 2')).selected, isTrue);
  expect(await r.badge('IT Row Album 2'), isFalse, reason: 'selected hides it');
  await r.shot('album-selecting');
  r.selection.clear();
  await r.settle();
  expect(await r.badge('IT Row Album 2'), isTrue, reason: 'back after clear');
}

/// Most played: rank badges, a selected row hides its rank. The plays are
/// seeded by the test.
Future<void> mostPlayedStates(RowsRig r) async {
  await r.go(HistoryLocations.mostPlayed);
  // Any ranked row: on a phone with a long history the seeded songs may
  // rank low and are reached by scrolling below.
  await r.app.pumpUntil(
    () => find
        .byWidgetPredicate((w) => w is KMediaCard && w.ranked)
        .evaluate()
        .isNotEmpty,
    what: 'a ranked row in Most played',
  );
  await r.scrollTop();
  final top = r.tester
      .widgetList<KMediaCard>(find.byType(KMediaCard))
      .where((c) => c.ranked)
      .first;
  expect(top.position, 1, reason: 'the list starts at rank 1');
  await r.shot('most-played');
  final seeded = [rowsAlbumTracks.first, rowsAlbumTracks[1], rowsNoArtist];
  for (final title in seeded) {
    final card = await r.read(title);
    expect(card.ranked, isTrue, reason: '$title is ranked');
    expect(card.position, greaterThanOrEqualTo(1), reason: '$title rank');
    expect(await r.badge(title), isTrue, reason: '$title rank badge');
  }
  expect(
    (await r.read(rowsNoArtist)).line2,
    r.l10n.libraryInfoUnknownArtist,
    reason: 'no artist tag',
  );
  await r.reveal(rowsAlbumTracks[1]);
  r.selection.toggle(r.ids[rowsAlbumTracks[1]]!);
  await r.settle();
  expect((await r.read(rowsAlbumTracks[1])).selected, isTrue);
  expect(await r.badge(rowsAlbumTracks[1]), isFalse, reason: 'selected hides');
  await r.shot('most-played-selecting');
  r.selection.clear();
  await r.settle();
  expect(await r.badge(rowsAlbumTracks[1]), isTrue, reason: 'back after clear');
}

/// A song without artist tag in Songs, History and the selection panel, an
/// album without artist and year in Albums, and the AI chat song row.
Future<void> unknownArtistStates(RowsRig r) async {
  final unknown = r.l10n.libraryInfoUnknownArtist;
  // The rows are read as list rows: an earlier pass or the user may have
  // left Songs as a grid.
  await r.container
      .read(libraryListViewsProvider.notifier)
      .setView(BrowseList.songs, CollectionView.list);
  await r.go(LibraryLocations.list(LibraryTab.songs));
  await r.reveal(rowsNoArtist);
  expect(r.cardWidget(rowsNoArtist).line2, unknown, reason: 'Songs row');
  await r.shot('songs-no-artist');

  await r.go(HistoryLocations.history);
  await r.reveal(rowsNoArtist);
  expect(r.cardWidget(rowsNoArtist).line2, unknown, reason: 'History row');
  await r.shot('history-no-artist');

  r.selection.toggle(r.ids[rowsNoArtist]!);
  await r.settle();
  await r.tester.tap(byIconButton(r.l10n.libraryPanelExpand).first);
  await r.settle();
  final panelRow = find.byType(SelectedSongRow);
  expect(panelRow, findsWidgets, reason: 'the selection panel lists the row');
  expect(
    find.descendant(of: panelRow.first, matching: find.text(unknown)),
    findsOneWidget,
    reason: 'panel row line 2',
  );
  await r.shot('panel-no-artist');
  await r.tester.tap(byIconButton(r.l10n.libraryPanelCollapse).first);
  await r.settle();
  r.selection.clear();
  await r.settle();

  await r.go(LibraryLocations.list(LibraryTab.albums));
  final bare = find.byWidgetPredicate(
    (w) =>
        (w is AlbumCard && w.album.title == rowsBareAlbumTitle) ||
        (w is AlbumTile && w.album.title == rowsBareAlbumTitle),
  );
  await r.waitForItems();
  await scrollTo(r.tester, bare, r.listScrollable(), loading: r.loadingRows);
  await r.settle();
  expect(
    find.descendant(of: bare.first, matching: find.text(unknown)),
    findsOneWidget,
    reason: 'album without artist and year',
  );
  await r.shot('album-no-artist');
}

/// The AI chat song row, shown over the app with the real providers.
Future<void> chatRowStates(RowsRig r) async {
  final remove = r.overlay(
    ChatKnownTracks(
      ids: {
        for (final t in [rowsNoArtist, rowsAlbumTracks.first]) r.ids[t]!.value,
      },
      child: Center(
        child: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ChatTrackRow(id: '${r.ids[rowsNoArtist]!.value}'),
              ChatTrackRow(id: '${r.ids[rowsAlbumTracks.first]!.value}'),
            ],
          ),
        ),
      ),
    ),
  );
  try {
    await r.app.pumpUntil(
      () => r.ov(find.text(rowsNoArtist)).evaluate().isNotEmpty,
      what: 'the chat song rows',
    );
    await r.settle();
    expect(r.ov(find.text(r.l10n.libraryInfoUnknownArtist)), findsOneWidget);
    expect(r.ov(find.text('Kanaru Fixture')), findsOneWidget);
    await r.shot('chat-rows');
  } finally {
    remove();
  }
}
