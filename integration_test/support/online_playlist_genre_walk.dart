import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/rows/section_see_all_title.dart';
import 'package:material_ui/material_ui.dart';

import 'online_playlist_genre_rig.dart';
import 'online_playlist_genre_shots.dart';

/// A card of a shelf or grid whose title is [title].
Finder cardTitled(String title) => find.descendant(
  of: find.byType(OnlineCardTile),
  matching: find.text(title),
);

Future<PgRig> _openKhamPha(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final rig = await openPgRig(tester, shell, b);
  await pumpUntilFound(tester, find.text('Thịnh hành hôm nay'));
  await pumpFor(tester, 600);
  return rig;
}

/// Khám phá with its `›` sections and the Thể loại icon, a shelf of track
/// cards (tap plays the shelf, long press opens the song menu), the playlist
/// page from a card (owner line, "N+ bài", paging, no "Hết danh sách"), and
/// the playlist card menu with its save and undo. Fixture-only: the data is
/// scripted; the `LIVE=1` run covers the real plugins.
Future<void> walkKhamPhaAndPlaylist(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final shot = PgShots(tester, shell, b);
  final rig = await _openKhamPha(tester, shell, b);

  // Tab bar: the Thể loại icon stands before the first tab; the list section
  // of 8 tracks is cut to 5 rows and has its `›`.
  expect(iconTip(l10n.onlineGenresTitle), findsOneWidget);
  expect(find.byType(SectionSeeAllTitle), findsWidgets);
  await shot('khampha-sections');

  // A shelf of track cards: a tap plays the whole shelf from that card.
  await scrollUntilFound(tester, find.text('New Music Videos'));
  await pumpFor(tester, 400);
  await shot('shelf-tracks');
  await tester.tap(cardTitled('Shape of You').first);
  await pumpFor(tester, 600);
  expect(rig.play.calls, hasLength(1));
  expect(rig.play.calls.last.tapped, 1);
  expect(rig.lastQueue, [for (var i = 0; i < 6; i++) 'mv-$i']);
  await shot('shelf-track-playing');
  await openMenuOf(tester, shot, cardTitled('Levitating'));
  expect(find.text(l10n.onlineMenuCopyLink), findsWidgets);
  await shot('shelf-track-menu');
  await closeOverlay(tester, find.text(l10n.onlineMenuCopyLink));

  // A playlist card opens the playlist page: owner on line 2, "30+ bài"
  // while there is a next page, numbered rows.
  await scrollUntilFound(tester, find.text('Playlist nổi bật'));
  await pumpFor(tester, 400);
  await shot('shelf-playlists');
  await tester.tap(cardTitled('Today’s Top Hits').first);
  await pumpUntilFound(tester, songRows);
  await pumpFor(tester, 800);
  expect(rig.runs('music.playlist'), 1);
  expect(find.text('Spotify'), findsWidgets);
  // The count is the end of the hero's third line ("Playlist · Audius · 30+ bài").
  expect(find.textContaining(l10n.onlineManySongs(30)), findsWidgets);
  await shot('playlist-first');

  // Scrolling to the end loads page 2: the count settles, no "Hết danh sách".
  await scrollToEnd(tester);
  expect(rig.script.pagesAsked, contains('page-2'));
  expect(find.text(l10n.onlineEndOfList), findsNothing);
  await shot('playlist-end');
  await scrollToStart(tester);
  expect(find.textContaining(l10n.onlineDetailSongCount(40)), findsWidgets);
  await shot('playlist-done');
  rig.router.pop();
  await pumpFor(tester, 700);
  expect(rig.location, '/online');

  // The playlist card menu: Lưu thành playlist saves at once, with an undo.
  await openMenuOf(tester, shot, cardTitled('RapCaviar').first);
  expect(find.text(l10n.onlineSaveAsPlaylist), findsOneWidget);
  await shot('playlist-card-menu');
  await tester.tap(find.text(l10n.onlineSaveAsPlaylist));
  await pumpFor(tester, 1200);
  expect(rig.saver.saved, hasLength(1));
  await shot('playlist-card-saved');
  await tester.tap(find.text(l10n.libraryMenuUndo));
  await pumpFor(tester, 600);
  expect(rig.saver.undone, hasLength(1));
  await pumpFor(tester, 5000);
}
