import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/ui/see_all/online_see_all_page.dart';
import 'package:material_ui/material_ui.dart';

import 'online_playlist_genre_rig.dart';
import 'online_playlist_genre_shots.dart';
import 'online_playlist_genre_walk.dart' show cardTitled;

final _seeAll = find.byType(OnlineSeeAllPage);

/// Opens the Xem tất cả page of the section titled [title] (the title is the
/// `›` target) and waits for it.
Future<void> _openSeeAll(WidgetTester tester, String title) async {
  await scrollUntilFound(tester, find.text(title));
  await tester.tap(find.text(title).first);
  await pumpUntilFound(tester, _seeAll);
  await pumpFor(tester, 800);
}

/// Xem tất cả from a tab section (rows, row tap plays, "Hết danh sách"), a
/// lazy section, a card-only section (grid, no song rows) and an artist
/// section.
Future<void> walkSeeAll(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final shot = PgShots(tester, shell, b);
  final rig = await openPgRig(tester, shell, b);
  await pumpUntilFound(tester, find.text('Thịnh hành hôm nay'));
  await pumpFor(tester, 600);

  // A tab's list section: every one of its 8 tracks, then the end.
  await _openSeeAll(tester, 'Thịnh hành hôm nay');
  expect(find.text(l10n.onlineDetailSongCount(8)), findsWidgets);
  await shot('seeall-tab-rows');
  await scrollToEnd(tester, flings: 4);
  expect(find.text(l10n.onlineEndOfList), findsOneWidget);
  await shot('seeall-tab-rows-end');
  // A row tap plays the whole section from that row.
  await tester.tap(find.text('Shape of You').first);
  await pumpFor(tester, 600);
  expect(rig.play.calls, hasLength(1));
  expect(rig.play.calls.last.tapped, 1);
  expect(rig.play.calls.last.cards, hasLength(8));
  rig.router.pop();
  await pumpFor(tester, 700);
  expect(rig.location, '/online');

  // The lazy section: loaded by the tab, then listed in full.
  await _openSeeAll(tester, 'Mới phát hành');
  expect(rig.runs('more'), 1);
  expect(songRows, findsWidgets);
  await shot('seeall-lazy-rows');
  rig.router.pop();
  await pumpFor(tester, 700);

  // A section of playlist cards only: a card grid, no song rows.
  await _openSeeAll(tester, 'Playlist cho bạn');
  expect(songRows, findsNothing);
  expect(cardTitled('RapCaviar'), findsWidgets);
  await shot('seeall-cards-grid');
  await scrollToEnd(tester, flings: 4);
  expect(find.text(l10n.onlineEndOfList), findsOneWidget);
  await shot('seeall-cards-grid-end');
  rig.router.pop();
  await pumpFor(tester, 700);

  // An artist section: the artist page, then the section's own page.
  await scrollUntilFound(tester, find.text('Nghệ sĩ nổi bật'));
  await tester.tap(cardTitled('The Weeknd').first);
  await pumpUntilFound(tester, songRows);
  await pumpFor(tester, 800);
  expect(rig.runs('music.artist'), 1);
  await shot('artist-page');
  await _openSeeAll(tester, 'Bài hát phổ biến');
  expect(find.text(l10n.onlineDetailSongCount(8)), findsWidgets);
  await shot('seeall-artist-rows');
  // Back goes Xem tất cả, artist page, source page.
  rig.router.pop();
  await pumpFor(tester, 700);
  expect(find.byType(OnlineSeeAllPage), findsNothing);
  rig.router.pop();
  await pumpFor(tester, 700);
  expect(rig.location, '/online');
}
