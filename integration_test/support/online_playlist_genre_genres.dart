import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/online/ui/see_all/online_see_all_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/online/ui/online_ui_support.dart' show sourceId;
import 'online_playlist_genre_fixture.dart';
import 'online_playlist_genre_rig.dart';
import 'online_playlist_genre_shots.dart';

/// Opens the Thể loại page the way the icon does and waits [ms].
Future<void> _openGenres(
  WidgetTester tester,
  PgRig rig, [
  int ms = 1000,
]) async {
  unawaited(rig.router.push(OnlineLocations.genres(sourceId)));
  await tester.pump();
  await pumpFor(tester, ms);
}

/// The genre tiles, the group headers and one genre page of each shape.
/// Fixture-only: multi-section, the empty page and the offline / invalid
/// bands of one genre have no live source.
Future<void> walkGenres(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final shot = PgShots(tester, shell, b);
  final rig = await openPgRig(tester, shell, b);
  await pumpUntilFound(tester, find.text('Thịnh hành hôm nay'));
  // The icon in the tab bar opens the page.
  await tester.tap(iconTip(l10n.onlineGenresTitle));
  await pumpFor(tester, 1200);
  expect(rig.runs('music.genre'), 1);
  expect(find.text('Thể loại chính'), findsOneWidget);
  expect(find.text('Tâm trạng'), findsOneWidget);
  expect(find.byType(KColorTile), findsWidgets);
  await shot('genres-loaded');

  // One genre, one flat list: head line, "30+ bài", paging, the end.
  await tester.tap(find.text('Pop'));
  await pumpUntilFound(tester, songRows);
  await pumpFor(tester, 600);
  expect(find.textContaining('Thể loại chính'), findsWidgets);
  expect(find.text(l10n.onlineManySongs(30)), findsWidgets);
  await shot('genre-flat-more');
  await scrollToEnd(tester);
  expect(rig.script.pagesAsked, contains('p2'));
  expect(find.text(l10n.onlineEndOfList), findsOneWidget);
  await shot('genre-flat-end');
  // The count bar is the first sliver: it is built again at the top.
  await scrollToStart(tester);
  expect(find.text(l10n.onlineDetailSongCount(40)), findsWidgets);
  await tester.tap(songRows.first);
  await pumpFor(tester, 600);
  expect(rig.play.calls, hasLength(1));
  expect(rig.play.calls.last.cards, hasLength(40));
  rig.router.pop();
  await pumpFor(tester, 700);

  // One genre of several sections reads like a tab, with `›`.
  await tester.tap(find.text('Chill'));
  await pumpUntilFound(tester, find.text('Bài hát'));
  await pumpFor(tester, 600);
  await shot('genre-multi');
  await tester.tap(find.text('Bài hát'));
  await pumpUntilFound(tester, find.byType(OnlineSeeAllPage));
  await pumpFor(tester, 600);
  expect(find.text(l10n.onlineDetailSongCount(8)), findsWidgets);
  await shot('genre-multi-seeall');
  rig.router.pop();
  await pumpFor(tester, 700);
  rig.router.pop();
  await pumpFor(tester, 700);

  // Empty page: no rows, one message (or the unreadable-data band: the
  // log says which).
  await tester.tap(find.text('Jazz'));
  await pumpFor(tester, 1200);
  expect(songRows, findsNothing);
  final empty = find.text(l10n.onlineDetailEmpty).evaluate().isNotEmpty;
  final invalid = find
      .text(l10n.onlineInvalidDataTitle('Audius'))
      .evaluate()
      .isNotEmpty;
  // ignore: avoid_print
  print('STEP genre-empty fixture-only message=$empty invalidBand=$invalid');
  expect(empty || invalid, isTrue);
  await shot('genre-empty');
  rig.router.pop();
  await pumpFor(tester, 700);

  // Failures of one genre: offline and unreadable data.
  await tester.tap(find.text('Offline'));
  await pumpFor(tester, 1200);
  expect(find.text(l10n.onlineOfflineTitle), findsOneWidget);
  await shot('genre-offline');
  rig.router.pop();
  await pumpFor(tester, 700);
  await tester.tap(find.text('Broken'));
  await pumpFor(tester, 1200);
  expect(find.text(l10n.onlineInvalidDataTitle('Audius')), findsOneWidget);
  await shot('genre-invalid');
}

/// Whole-page states of Thể loại and of one genre: loading, the failure
/// bands of the list, the icon in the header of a one-tab source, and 200 %
/// text.
Future<void> genreStates(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final shot = PgShots(tester, shell, b);

  // Thể loại loading, then loaded when the answer comes.
  var gate = Completer<void>();
  var rig = await openPgRig(
    tester,
    shell,
    b,
    variant: PgVariant.genresHeld,
    gate: gate,
  );
  await pumpUntilFound(tester, find.text('Thịnh hành hôm nay'));
  await _openGenres(tester, rig, 600);
  expect(find.text('Pop'), findsNothing);
  await shot('genres-loading');
  gate.complete();
  await pumpFor(tester, 800);
  expect(find.text('Pop'), findsOneWidget);

  // The list's bands: unreadable data, no network.
  rig = await openPgRig(tester, shell, b, variant: PgVariant.genresInvalid);
  await _openGenres(tester, rig);
  expect(find.text(l10n.onlineInvalidDataTitle('Audius')), findsOneWidget);
  await shot('genres-invalid');
  rig = await openPgRig(tester, shell, b, variant: PgVariant.genresOffline);
  await _openGenres(tester, rig);
  expect(find.text(l10n.onlineOfflineTitle), findsOneWidget);
  await shot('genres-offline');

  // One genre loading: the head line stands above the skeleton.
  gate = Completer<void>();
  rig = await openPgRig(
    tester,
    shell,
    b,
    variant: PgVariant.genreHeld,
    gate: gate,
  );
  await _openGenres(tester, rig);
  await tester.tap(find.text('Pop'));
  await pumpFor(tester, 600);
  expect(find.textContaining('Thể loại chính'), findsWidgets);
  expect(songRows, findsNothing);
  await shot('genre-flat-loading');
  gate.complete();
  await pumpFor(tester, 800);
  expect(songRows, findsWidgets);

  // A source whose `home` is one page: the icon moves to the header.
  rig = await openPgRig(tester, shell, b, variant: PgVariant.onePage);
  await pumpUntilFound(tester, find.text('Thịnh hành hôm nay'));
  expect(iconTip(l10n.onlineGenresTitle), findsOneWidget);
  await shot('genres-icon-header');
  await tester.tap(iconTip(l10n.onlineGenresTitle));
  await pumpFor(tester, 1000);
  expect(rig.runs('music.genre'), 1);
}

/// Thể loại loaded at 200 % text.
Future<void> genresLargeText(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final shot = PgShots(tester, shell, b);
  final rig = await openPgRig(tester, shell, b, textScale: 2);
  await _openGenres(tester, rig);
  expect(find.text('Pop'), findsOneWidget);
  await shot('genres-text200');
}
