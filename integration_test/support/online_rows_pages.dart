import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/ui/rows/online_card_row.dart';

import 'online_rows_expect.dart';
import 'online_rows_finders.dart';
import 'online_rows_home.dart';
import 'online_rows_rig.dart';
import 'online_rows_shots.dart';

/// Opens the page of [kind] and waits for its first row.
Future<void> openPage(
  WidgetTester tester,
  RowsRig rig,
  OnlineCardKind kind,
  String id,
  String name,
  String firstRow,
) async {
  await waitForShelves(tester);
  await rig.pushPage(kind, id, name);
  await waitUntil(
    tester,
    () => mediaCard(firstRow).evaluate().isNotEmpty,
    'the $kind page to show "$firstRow"',
  );
  await settleFor(tester, 400);
}

/// A row of an album or playlist page: playing, then paused, then stopped.
Future<void> playingStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
  String title,
  String name,
) async {
  final card = mediaCard(title);
  await playCard(rig, card, title);
  await expectPlayingLook(rig, card, title, playing: true);
  await shotOf(tester, shot, '${styleTag(rig)}$name-playing', [card]);
  rig.play.setPlaying(false);
  await expectPlayingLook(rig, card, title, playing: false);
  await shotOf(tester, shot, '${styleTag(rig)}$name-paused', [card]);
  rig.play.stop();
  await waitUntil(
    tester,
    () => !rowOf(tester, title).current,
    'the row "$title" to stop being current',
  );
}

/// The album page: every row numbered by its place, the lines of an artist
/// from `artist`, from `artists` only, with a subtitle and with none, a
/// track that has lyrics and no "Lời" label.
Future<void> albumPageStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
) async {
  final style = rig.style.value;
  await openPage(
    tester,
    rig,
    OnlineCardKind.album,
    'album-page',
    'After Hours',
    'Alone Again',
  );
  const titles = [
    'Alone Again',
    'Too Late',
    'Hardest To Love',
    'Scared To Live',
  ];
  for (final (i, title) in titles.indexed) {
    expectRowNumber(tester, title, position: i + 1, max: 14);
    expectNumberMark(tester, title, numbered: true, style: style);
  }
  expectRowLines(tester, 'Alone Again', line2: 'The Weeknd');
  expectRowLines(tester, 'Too Late', line2: 'The Weeknd, Doja Cat');
  expectRowLines(
    tester,
    'Hardest To Love',
    line2: 'The Weeknd',
    line3: 'Bản live',
  );
  expectRowLines(
    tester,
    'Scared To Live',
    line2: rig.l10n.libraryInfoUnknownArtist,
  );
  final lyrics = tester.widget<OnlineCardRow>(
    find.byWidgetPredicate(
      (w) => w is OnlineCardRow && w.card.title == 'Alone Again',
    ),
  );
  expect(lyrics.card.hasLyrics, isTrue, reason: 'the row has lyrics');
  expectNoLyricsLabel(tester);
  await shotOf(tester, shot, '${styleTag(rig)}album-page', [
    mediaCard('Alone Again'),
  ]);
  await playingStates(tester, rig, shot, 'Too Late', 'album');
  expectNoErrors(tester, 'the album page');
  await rig.popPage();
}

/// The playlist page: numbers, the album name on line 3 where there is no
/// subtitle.
Future<void> playlistPageStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
) async {
  final style = rig.style.value;
  await openPage(
    tester,
    rig,
    OnlineCardKind.playlist,
    'playlist-page',
    'Today’s Top Hits',
    'Blinding Lights',
  );
  const titles = [
    'Blinding Lights',
    'Shape of You',
    'Levitating',
    'Save Your Tears',
  ];
  for (final (i, title) in titles.indexed) {
    expectRowNumber(tester, title, position: i + 1, max: 12);
    expectNumberMark(tester, title, numbered: true, style: style);
  }
  expectRowLines(
    tester,
    'Blinding Lights',
    line2: 'The Weeknd',
    line3: 'After Hours',
  );
  expectRowLines(tester, 'Shape of You', line2: 'Ed Sheeran');
  expectRowLines(tester, 'Levitating', line2: 'Dua Lipa', line3: 'Remix');
  expectNoLyricsLabel(tester);
  await shotOf(tester, shot, '${styleTag(rig)}playlist-page', [
    mediaCard('Blinding Lights'),
  ]);
  await playingStates(tester, rig, shot, 'Shape of You', 'playlist');
  expectNoErrors(tester, 'the playlist page');
  await rig.popPage();
}

/// The artist page: "Bài nổi bật" has covers and no numbers in either style;
/// line 3 is the play count, else the album.
Future<void> artistPageStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
) async {
  final style = rig.style.value;
  final l10n = rig.l10n;
  await openPage(
    tester,
    rig,
    OnlineCardKind.artist,
    'artist-page',
    'The Weeknd',
    'Blinding Lights',
  );
  await shot('${styleTag(rig)}artist-page');
  expect(find.text(l10n.onlineTopSongsTitle), findsOneWidget);
  await revealItem(tester, mediaCard('Dance Monkey'));
  const top = [
    'Blinding Lights',
    'Levitating',
    'As It Was',
    'Watermelon Sugar',
    'Dance Monkey',
  ];
  for (final title in top) {
    expectRowNumber(tester, title, position: null);
    expectNumberMark(tester, title, numbered: false, style: style);
  }
  expectRowLines(
    tester,
    'Blinding Lights',
    line2: 'The Weeknd',
    line3: l10n.onlinePlaysCount(2400000000),
  );
  expectRowLines(
    tester,
    'Levitating',
    line2: 'The Weeknd',
    line3: l10n.onlinePlaysCount(1200000000),
  );
  expectRowLines(tester, 'As It Was', line2: 'The Weeknd', line3: 'Starboy');
  expectRowLines(
    tester,
    'Watermelon Sugar',
    line2: 'The Weeknd',
    line3: 'Single',
  );
  expectRowLines(tester, 'Dance Monkey', line2: 'The Weeknd');
  expectNoLyricsLabel(tester);
  expectNoErrors(tester, 'the artist page');
  await rig.popPage();
}
