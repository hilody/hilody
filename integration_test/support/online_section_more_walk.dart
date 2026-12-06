import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru/src/online/ui/see_all/online_see_all_page.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/online/ui/online_ui_support.dart' show sourceId;
import 'online_playlist_genre_rig.dart';
import 'online_playlist_genre_shots.dart';
import 'online_playlist_genre_walk.dart' show cardTitled;
import 'online_section_more_data.dart';
import 'online_section_more_steps.dart';

Future<PgRig> _open(WidgetTester tester, ShotShell s, Brightness b) async {
  final rig = await openPgRig(
    tester,
    s,
    b,
    scripted: SmScript(),
    scripts: smScripts,
  );
  await pumpUntilFound(tester, find.text('Top Songs'));
  await pumpFor(tester, 600);
  return rig;
}

/// The tab: `›` on a list with `more` (3 rows) and on every titled shelf,
/// none on a plain 3-row list, no ‹ ›; each `›` opens its page.
Future<void> walkTabMore(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final shot = PgShots(tester, shell, b);
  final rig = await _open(tester, shell, b);
  expect(seeAllOf('Top Songs'), findsOneWidget);
  expect(iconTip(l10n.onlineShelfScrollBack), findsNothing);
  expect(iconTip(l10n.onlineShelfScrollForward), findsNothing);
  await shot('tab-sections');
  await scrollUntilFound(tester, find.text('Quick Picks'));
  expect(seeAllOf('Quick Picks'), findsNothing);
  expect(seeAllOf('Playlists For You'), findsOneWidget);
  expect(iconTip(l10n.onlineShelfScrollForward), findsNothing);
  await shot('tab-sections-lower');
  await scrollToStart(tester);

  // List with `more`: rows, "25+ bài", paging, "33 bài", the end.
  await openSeeAll(tester, 'Top Songs');
  expect(rig.location, contains('/paged'));
  expect(rig.runs('moretracks'), 1);
  expect(find.text(l10n.onlineManySongs(25)), findsWidgets);
  await shot('more-rows');
  await scrollToEnd(tester);
  expect(find.text(l10n.onlineEndOfList), findsOneWidget);
  await shot('more-rows-end');
  // The play bar is the first sliver: back at the start it is on screen again.
  jumpToStart(tester);
  await pumpFor(tester, 300);
  expect(find.text(l10n.onlineDetailSongCount(33)), findsWidgets);
  await tester.tap(songRows.first);
  await pumpFor(tester, 600);
  expect(rig.play.calls.last.cards, hasLength(33));
  await back(tester, rig, '/online');

  // Track shelf with `more`: one page of 10, the end at once.
  await openSeeAll(tester, 'Hot Tracks');
  expect(find.text(l10n.onlineDetailSongCount(10)), findsWidgets);
  await shot('more-shelf-tracks');
  await scrollToEnd(tester);
  expect(find.text(l10n.onlineEndOfList), findsOneWidget);
  await back(tester, rig, '/online');

  // Playlist shelf with `more`: a grid with no play bar, two pages.
  await openSeeAll(tester, 'Featured Playlists');
  expect(songRows, findsNothing);
  expect(cardTitled('RapCaviar'), findsWidgets);
  await shot('more-grid');
  await scrollToEnd(tester);
  expect(find.text(l10n.onlineEndOfList), findsOneWidget);
  await shot('more-grid-end');
  await back(tester, rig, '/online');

  // Shelf without `more`: Xem tất cả of its loaded cards, no plugin run.
  final runs = rig.runs('moreplaylists');
  await openSeeAll(tester, 'Playlists For You');
  expect(find.byType(OnlineSeeAllPage), findsOneWidget);
  expect(rig.runs('moreplaylists'), runs);
  expect(songRows, findsNothing);
  await shot('seeall-shelf-grid');
  await back(tester, rig, '/online');
}

/// The artist page: Top Songs `›` → more page, Albums `›` → grid page.
Future<void> walkArtistMore(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final shot = PgShots(tester, shell, b);
  final rig = await _open(tester, shell, b);
  unawaited(rig.router.push(OnlineLocations.artist(sourceId, 'art-0')));
  await pumpUntilFound(tester, songRows);
  await pumpFor(tester, 800);
  await shot('artist-page');
  await openSeeAll(tester, 'Top Songs');
  expect(rig.location, contains('/paged'));
  expect(find.text(l10n.onlineManySongs(25)), findsWidgets);
  await shot('artist-more-rows');
  await scrollToEnd(tester);
  jumpToStart(tester);
  await pumpFor(tester, 300);
  expect(find.text(l10n.onlineDetailSongCount(31)), findsWidgets);
  await back(tester, rig);
  expect(find.text('Top Songs'), findsWidgets);
  await openSeeAll(tester, 'Albums');
  expect(rig.location, contains('/paged'));
  expect(songRows, findsNothing);
  await shot('artist-more-albums');
  await back(tester, rig);
  await back(tester, rig, '/online');
}

/// Search: a shelf with a chip filter → `›` picks the chip; a plain shelf →
/// `›` opens its loaded cards.
Future<void> walkSearchMore(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final shot = PgShots(tester, shell, b);
  final rig = await _open(tester, shell, b);
  unawaited(rig.router.push(OnlineLocations.results(sourceId, 'ed sheeran')));
  await pumpUntilFound(tester, find.text('Artists'));
  await pumpFor(tester, 600);
  // The lists build lazily: on the desktop the Playlists shelf is below the
  // fold, so check each shelf where it is on screen.
  for (final t in const ['Songs', 'Artists']) {
    expect(seeAllOf(t), findsOneWidget);
  }
  expect(iconTip(l10n.onlineShelfScrollForward), findsNothing);
  await shot('search-sections');
  await scrollUntilFound(tester, find.text('Playlists'));
  expect(seeAllOf('Playlists'), findsOneWidget);
  await tester.tap(seeAllOf('Playlists'));
  await pumpUntilFound(tester, find.byType(OnlineSeeAllPage));
  await pumpFor(tester, 700);
  expect(cardTitled('RapCaviar'), findsWidgets);
  await shot('search-seeall-playlists');
  await back(tester, rig);
  await scrollUntilFound(tester, find.text('Artists'));
  await tester.tap(seeAllOf('Artists'));
  await pumpFor(tester, 1000);
  expect(scriptOf(rig).searchFilters, contains('artists'));
  await shot('search-chip-artists');
}
