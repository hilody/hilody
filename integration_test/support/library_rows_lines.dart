import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/library_tabs.dart';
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
    show Center, Column, MainAxisSize, Scrollable, ScrollableState, SizedBox;

import 'library_rows_rig.dart';

/// Album page: number badges, empty third line, the same at 200 % text, and
/// while selecting (the selected row hides its number).
Future<void> albumPageStates(RowsRig r) async {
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
  void expectRows() {
    for (final (i, title) in rowsAlbumTracks.indexed) {
      final card = r.cardWidget(title);
      expect(card.line2, 'Kanaru Fixture', reason: '$title line 2');
      expect(card.line3, isNull, reason: '$title line 3 is empty');
      expect(card.positionMax, 101, reason: '$title column width');
      // The track without a number counts as numbered (0) and has no badge.
      expect(card.position, const [1, 2, 101, 0][i], reason: '$title number');
      expect(r.hasBadge(title), i != 3, reason: '$title badge');
    }
  }

  expectRows();
  await r.shot('album');
  r.textScale(2);
  await r.settle();
  expectRows();
  await r.shot('album-200');
  r.resetTextScale();
  await r.settle();

  r.selection.toggle(r.ids['IT Row Album 2']!);
  await r.settle();
  expect(r.cardWidget('IT Row Album 2').selected, isTrue);
  expect(r.hasBadge('IT Row Album 2'), isFalse, reason: 'selected hides it');
  expect(r.hasBadge('IT Row Album 1'), isTrue, reason: 'others keep theirs');
  expect(r.hasBadge('IT Row Album 101'), isTrue);
  await r.shot('album-selecting');
  r.selection.clear();
  await r.settle();
  expect(r.hasBadge('IT Row Album 2'), isTrue, reason: 'back after clear');
}

/// Most played: rank badges, a selected row hides its rank. The plays are
/// seeded by the test (see `seedPlays`).
Future<void> mostPlayedStates(RowsRig r) async {
  await r.go(HistoryLocations.mostPlayed);
  await r.app.pumpUntil(
    () => r.rowText(rowsAlbumTracks.first).evaluate().isNotEmpty,
    what: 'the seeded songs in Most played',
  );
  final seeded = [rowsAlbumTracks.first, rowsAlbumTracks[1], rowsNoArtist];
  for (final title in seeded) {
    await r.reveal(title);
    final card = r.cardWidget(title);
    expect(card.ranked, isTrue, reason: '$title is ranked');
    expect(card.position, greaterThanOrEqualTo(1), reason: '$title rank');
    expect(r.hasBadge(title), isTrue, reason: '$title rank badge');
  }
  expect(
    r.cardWidget(rowsNoArtist).line2,
    r.l10n.libraryInfoUnknownArtist,
    reason: 'no artist tag',
  );
  await r.shot('most-played');
  r.selection.toggle(r.ids[rowsAlbumTracks[1]]!);
  await r.settle();
  expect(r.cardWidget(rowsAlbumTracks[1]).selected, isTrue);
  expect(r.hasBadge(rowsAlbumTracks[1]), isFalse, reason: 'selected hides');
  expect(r.hasBadge(rowsAlbumTracks.first), isTrue);
  await r.shot('most-played-selecting');
  r.selection.clear();
  await r.settle();
}

/// A song without artist tag in Songs, History and the selection panel, an
/// album without artist and year in Albums, and the AI chat song row.
Future<void> unknownArtistStates(RowsRig r) async {
  final unknown = r.l10n.libraryInfoUnknownArtist;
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
  await r.tester.tap(find.byTooltip(r.l10n.libraryPanelExpand).first);
  await r.settle();
  final panelRow = find.byType(SelectedSongRow);
  expect(panelRow, findsWidgets, reason: 'the selection panel lists the row');
  expect(
    find.descendant(of: panelRow.first, matching: find.text(unknown)),
    findsOneWidget,
    reason: 'panel row line 2',
  );
  await r.shot('panel-no-artist');
  await r.tester.tap(find.byTooltip(r.l10n.libraryPanelCollapse).first);
  await r.settle();
  r.selection.clear();
  await r.settle();

  await r.go(LibraryLocations.list(LibraryTab.albums));
  final bare = find.byWidgetPredicate(
    (w) =>
        (w is AlbumCard && w.album.title == rowsBareAlbumTitle) ||
        (w is AlbumTile && w.album.title == rowsBareAlbumTitle),
  );
  await r.app.pumpUntil(
    () => find.byType(Scrollable).evaluate().isNotEmpty,
    what: 'the albums list',
  );
  final list = r.listScrollable();
  r.tester.state<ScrollableState>(list).position.jumpTo(0);
  await r.tester.pump();
  await r.tester.scrollUntilVisible(
    bare,
    300,
    scrollable: list,
    maxScrolls: 400,
  );
  await r.settle();
  expect(
    find.descendant(of: bare, matching: find.text(unknown)),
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
