import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'online_rows_data.dart';
import 'online_rows_expect.dart';
import 'online_rows_finders.dart';
import 'online_rows_rig.dart';
import 'online_rows_shots.dart';

/// Screenshot-name part of the number style: empty for the default, so the
/// column pass is named apart.
String styleTag(RowsRig rig) =>
    rig.style.value == KRowNumberStyle.column ? 'column-' : '';

/// Waits for the shelves of the first tab.
Future<void> waitForShelves(WidgetTester tester) => waitUntil(
  tester,
  () => gridCard('After Hours').evaluate().isNotEmpty,
  'the shelves of the first tab',
);

/// Opens the tab titled [title] and waits for [ready] to be built.
Future<void> openTab(WidgetTester tester, String title, Finder ready) async {
  await tester.tap(find.text(title));
  await waitUntil(
    tester,
    () => ready.evaluate().isNotEmpty,
    'the tab "$title" to show $ready',
  );
  await settleFor(tester, 300);
}

/// Source home, first tab: the shelves of albums, songs, playlists and
/// artists and the mixed shelf, each card with its kind's look and lines.
Future<void> shelvesStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
) async {
  final unknown = rig.l10n.libraryInfoUnknownArtist;
  await waitForShelves(tester);
  const album = OnlineCardKind.album;
  const track = OnlineCardKind.track;
  expectTile(tester, album, 'After Hours', subtitle: 'The Weeknd');
  expectTile(tester, album, 'Dawn FM', subtitle: '2022 · 16 bài');
  expectTile(tester, album, 'Starboy', subtitle: 'Album · $rowsSource');
  await revealItem(tester, gridCard('Shape of You'));
  expectTile(
    tester,
    track,
    'Blinding Lights',
    subtitle: 'The Weeknd',
    detail: 'After Hours • 3:20',
  );
  expectTile(
    tester,
    track,
    'Perfect Duet',
    subtitle: 'Ed Sheeran, Beyoncé',
    detail: 'Divide • 4:19',
  );
  expectTile(tester, track, 'Levitating', subtitle: unknown, detail: '3:23');
  expectTile(tester, track, 'Shape of You', subtitle: 'Ed Sheeran', detail: '');
  await scrollToTop(tester);
  await shot('home-shelves-albums-songs');

  await revealItem(tester, gridCard('Chill Hits'));
  const playlist = OnlineCardKind.playlist;
  expectTile(tester, playlist, 'Today’s Top Hits', subtitle: '50 bài');
  expectTile(tester, playlist, 'RapCaviar', subtitle: 'Spotify');
  expectTile(
    tester,
    playlist,
    'Chill Hits',
    subtitle: 'Playlist · $rowsSource',
  );
  await revealItem(tester, gridCard('Harry Styles'));
  const artist = OnlineCardKind.artist;
  expectTile(tester, artist, 'The Weeknd', subtitle: '12,3 Tr nghe');
  expectTile(tester, artist, 'Dua Lipa', subtitle: 'Nghệ sĩ · $rowsSource');
  expectTile(tester, artist, 'Harry Styles', subtitle: '9 Tr nghe');
  await shot('home-shelves-playlists-artists');

  await revealItem(tester, gridCard('Billie Eilish'));
  expectTile(
    tester,
    track,
    'Save Your Tears',
    subtitle: 'The Weeknd',
    detail: 'After Hours • 3:20',
  );
  expectTile(tester, album, 'Midnights', subtitle: 'Taylor Swift');
  expectTile(tester, playlist, 'Pop Rising', subtitle: '30 bài');
  expectTile(
    tester,
    artist,
    'Billie Eilish',
    subtitle: 'Nghệ sĩ · $rowsSource',
  );
  // A shelf of several kinds keeps every card at the top of its cell.
  final tops = {
    for (final t in [
      'Save Your Tears',
      'Midnights',
      'Pop Rising',
      'Billie Eilish',
    ])
      tester.getTopLeft(gridCard(t)).dy.roundToDouble(),
  };
  expect(tops, hasLength(1), reason: 'cards of the mixed shelf share one top');
  await shot('home-shelf-mixed');
  expectNoErrors(tester, 'the shelves');
}

/// A song card of a shelf: playing, playing with ♥, paused, and ♥ alone.
Future<void> shelfSongStates(
  WidgetTester tester,
  RowsRig rig,
  RowsShots shot,
) async {
  await waitForShelves(tester);
  await revealItem(tester, gridCard('Blinding Lights'));
  final card = gridCard('Blinding Lights');
  expect(announcing(tester, rig.l10n.libraryNowPlaying), 0);
  expectNotPlaying(tester, card, 'Blinding Lights');

  await playCard(rig, card, 'Blinding Lights');
  expect(rig.play.calls.last.tapped, 0, reason: 'the tapped shelf card');
  expect(
    [for (final c in rig.play.calls.last.cards) c.id],
    ['sh-0', 'sh-1', 'sh-2', 'sh-3'],
    reason: 'a shelf plays its own songs',
  );
  await expectPlayingLook(rig, card, 'Blinding Lights', playing: true);
  expectNotPlaying(tester, gridCard('Perfect Duet'), 'Perfect Duet');
  await shot('shelf-song-playing');

  await tapHeart(tester, card);
  await waitUntil(
    tester,
    () => rig.favourites.has('sh-0') && heartIn(tester, card)!.favorite,
    'the ♥ of "Blinding Lights" to fill',
  );
  await shot('shelf-song-playing-favourite');

  rig.play.setPlaying(false);
  await expectPlayingLook(rig, card, 'Blinding Lights', playing: false);
  expect(heartIn(tester, card)!.favorite, isTrue);
  await shot('shelf-song-paused');

  rig.play.stop();
  await waitUntil(
    tester,
    () => !tileOf(tester, 'Blinding Lights').current,
    'the shelf card to stop being current',
  );
  await tapHeart(tester, card);
  await waitUntil(
    tester,
    () => !rig.favourites.has('sh-0') && !heartIn(tester, card)!.favorite,
    'the ♥ of "Blinding Lights" to empty again',
  );

  final other = gridCard('Perfect Duet');
  await tapHeart(tester, other);
  await waitUntil(
    tester,
    () => rig.favourites.has('sh-1') && heartIn(tester, other)!.favorite,
    'the ♥ of "Perfect Duet" to fill',
  );
  expect(heartIn(tester, card)!.favorite, isFalse);
  await shot('shelf-song-favourite');
  await tapHeart(tester, other);
  await waitUntil(
    tester,
    () => !rig.favourites.has('sh-1'),
    'the ♥ of "Perfect Duet" to empty again',
  );
  expectNoErrors(tester, 'the shelf song card');
}
