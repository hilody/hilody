import 'package:flutter/widgets.dart' show Axis, Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'online_rows_data.dart';
import 'online_rows_expect.dart';
import 'online_rows_finders.dart';
import 'online_rows_rig.dart';
import 'online_rows_shots.dart';

/// Screenshot-name part of the number style: empty for the default, so the
/// column pass is named apart.
String styleTag(RowsRig rig) =>
    rig.style.value == KRowNumberStyle.column ? 'column-' : '';

/// Waits for the shelves of the first tab, going back to that tab when
/// another one is open (the pager builds only the tab on screen).
Future<void> waitForShelves(WidgetTester tester) async {
  const first = 'Khám phá';
  final shelves = gridCard('After Hours');
  if (shelves.evaluate().isEmpty && find.text(first).evaluate().isNotEmpty) {
    await tester.tap(find.text(first).first);
    await tester.pump();
  }
  await waitUntil(
    tester,
    () => shelves.evaluate().isNotEmpty,
    'the shelves of the first tab',
  );
}

/// Opens the tab titled [title] and waits for [ready] to be built, once: the
/// source home keeps a tab it has loaded alive, and while the pager slides
/// the card of the tab being left is in the window as well.
Future<void> openTab(WidgetTester tester, String title, Finder ready) async {
  await tester.tap(find.text(title));
  // The slide and the scripted answer, then the check.
  await settleFor(tester, 800);
  await waitUntil(
    tester,
    () => ready.evaluate().length == 1,
    'the tab "$title" to show $ready alone',
  );
}

/// Brings the shelf card titled [title] on screen (a shelf builds only the
/// cards near its window), then checks it with [expectTile].
Future<void> shelfTile(
  WidgetTester tester,
  OnlineCardKind kind,
  String title, {
  required String subtitle,
  String? detail,
}) async {
  await revealItem(tester, gridCard(title));
  expectTile(tester, kind, title, subtitle: subtitle, detail: detail);
}

/// The four kinds of the mixed shelf, one card each.
const mixedShelfCards = [
  'Save Your Tears',
  'Midnights',
  'Pop Rising',
  'Billie Eilish',
];

/// Shots of the mixed shelf "Dành cho bạn", title and every card in full
/// (lines and bottoms). When the shelf is wider than the window (a phone) a
/// second shot, `<state>-end`, shows the far end; together the shots must
/// have shown every one of the four kinds whole. [canExceed]: the shelf can
/// be higher than the page (large text), then its top and what the window
/// holds are the shot.
Future<void> mixedShelfShots(
  WidgetTester tester,
  RowsShots shot,
  String state, {
  bool canExceed = false,
}) async {
  final seen = <String>{};
  void collect() {
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    for (final t in mixedShelfCards) {
      final card = gridCard(t);
      if (card.evaluate().isEmpty) continue;
      final rect = tester.getRect(card);
      if (rect.left >= -0.5 && rect.right <= width + 0.5) seen.add(t);
    }
  }

  final first = gridCard(mixedShelfCards.first);
  await revealItem(tester, first);
  await scrollShelvesToStart(tester);
  List<Finder> subjects() => [
    sectionTitle('Dành cho bạn'),
    shelfOf(gridCard(mixedShelfCards.first)),
  ];
  await shotOf(tester, shot, state, subjects(), canExceed: canExceed);
  collect();
  final position = Scrollable.of(
    tester.element(first),
    axis: Axis.horizontal,
  ).position;
  if (position.maxScrollExtent > 0) {
    position.jumpTo(position.maxScrollExtent);
    await tester.pump(const Duration(milliseconds: 200));
    collect();
    await shotOf(tester, shot, '$state-end', [
      sectionTitle('Dành cho bạn'),
      shelfOf(gridCard(mixedShelfCards.last)),
    ], canExceed: canExceed);
  }
  expect(
    seen,
    unorderedEquals(mixedShelfCards),
    reason: 'the shots of the mixed shelf show all four kinds whole',
  );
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
  await shelfTile(tester, album, 'After Hours', subtitle: 'The Weeknd');
  await shelfTile(tester, album, 'Dawn FM', subtitle: '2022 · 16 bài');
  await shelfTile(tester, album, 'Starboy', subtitle: 'Album · $rowsSource');
  await revealItem(tester, gridCard('Shape of You'));
  await shelfTile(
    tester,
    track,
    'Blinding Lights',
    subtitle: 'The Weeknd',
    detail: 'After Hours • 3:20',
  );
  await shelfTile(
    tester,
    track,
    'Perfect Duet',
    subtitle: 'Ed Sheeran, Beyoncé',
    detail: 'Divide • 4:19',
  );
  await shelfTile(
    tester,
    track,
    'Levitating',
    subtitle: unknown,
    detail: '3:23',
  );
  await shelfTile(
    tester,
    track,
    'Shape of You',
    subtitle: 'Ed Sheeran',
    detail: '',
  );
  await scrollToTop(tester);
  await scrollShelvesToStart(tester);
  await shotOf(tester, shot, 'home-shelves-albums-songs', [
    sectionTitle('Album mới'),
    shelfOf(gridCard('After Hours')),
    sectionTitle('Bài hát mới'),
    shelfOf(gridCard('Blinding Lights')),
  ]);

  await revealItem(tester, gridCard('Chill Hits'));
  const playlist = OnlineCardKind.playlist;
  await shelfTile(tester, playlist, 'Today’s Top Hits', subtitle: '50 bài');
  await shelfTile(tester, playlist, 'RapCaviar', subtitle: 'Spotify');
  await shelfTile(
    tester,
    playlist,
    'Chill Hits',
    subtitle: 'Playlist · $rowsSource',
  );
  await revealItem(tester, gridCard('Harry Styles'));
  const artist = OnlineCardKind.artist;
  await shelfTile(tester, artist, 'The Weeknd', subtitle: '12,3 Tr nghe');
  await shelfTile(
    tester,
    artist,
    'Dua Lipa',
    subtitle: 'Nghệ sĩ · $rowsSource',
  );
  await shelfTile(tester, artist, 'Harry Styles', subtitle: '9 Tr nghe');
  await scrollShelvesToStart(tester);
  await shotOf(tester, shot, 'home-shelves-playlists-artists', [
    sectionTitle('Playlist nổi bật'),
    shelfOf(gridCard('Today’s Top Hits')),
    sectionTitle('Nghệ sĩ nổi bật'),
    shelfOf(gridCard('The Weeknd')),
  ]);

  await revealItem(tester, gridCard('Billie Eilish'));
  await shelfTile(
    tester,
    track,
    'Save Your Tears',
    subtitle: 'The Weeknd',
    detail: 'After Hours • 3:20',
  );
  await shelfTile(tester, album, 'Midnights', subtitle: 'Taylor Swift');
  await shelfTile(tester, playlist, 'Pop Rising', subtitle: '30 bài');
  await shelfTile(
    tester,
    artist,
    'Billie Eilish',
    subtitle: 'Nghệ sĩ · $rowsSource',
  );
  // A shelf of several kinds keeps every card at the top of its cell.
  final tops = <double>{};
  for (final t in [
    'Save Your Tears',
    'Midnights',
    'Pop Rising',
    'Billie Eilish',
  ]) {
    tops.add((await shelfCardTop(tester, t)).roundToDouble());
  }
  expect(tops, hasLength(1), reason: 'cards of the mixed shelf share one top');
  await mixedShelfShots(tester, shot, 'home-shelf-mixed');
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
  await scrollShelvesToStart(tester);
  await shotOf(
    tester,
    shot,
    'shelf-song-playing',
    [sectionTitle('Bài hát mới'), shelfOf(gridCard('Blinding Lights'))],
    whole: [card],
  );

  await tapHeart(tester, card);
  await waitUntil(
    tester,
    () => rig.favourites.has('sh-0') && heartIn(tester, card)!.favorite,
    'the ♥ of "Blinding Lights" to fill',
  );
  await scrollShelvesToStart(tester);
  await shotOf(
    tester,
    shot,
    'shelf-song-playing-favourite',
    [sectionTitle('Bài hát mới'), shelfOf(gridCard('Blinding Lights'))],
    whole: [card],
  );

  rig.play.setPlaying(false);
  await expectPlayingLook(rig, card, 'Blinding Lights', playing: false);
  expect(heartIn(tester, card)!.favorite, isTrue);
  await scrollShelvesToStart(tester);
  await shotOf(
    tester,
    shot,
    'shelf-song-paused',
    [sectionTitle('Bài hát mới'), shelfOf(gridCard('Blinding Lights'))],
    whole: [card],
  );

  rig.play.stop();
  await waitUntil(
    tester,
    () => !tileOf(tester, 'Blinding Lights').current,
    'the shelf card to stop being current',
  );
  await tapHeart(tester, card);
  await _confirmUnfavorite(tester, rig, 'Blinding Lights');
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
  await scrollShelvesToStart(tester);
  await shotOf(
    tester,
    shot,
    'shelf-song-favourite',
    [sectionTitle('Bài hát mới'), shelfOf(gridCard('Blinding Lights'))],
    whole: [other, card],
  );
  await tapHeart(tester, other);
  await _confirmUnfavorite(tester, rig, 'Perfect Duet');
  await waitUntil(
    tester,
    () => !rig.favourites.has('sh-1') && !heartIn(tester, other)!.favorite,
    'the ♥ of "Perfect Duet" to empty again',
  );
  expectNoErrors(tester, 'the shelf song card');
}

/// Confirms the unfavorite dialog shown for an in-Library online song and
/// waits for the modal barrier to clear before the next tap.
Future<void> _confirmUnfavorite(
  WidgetTester tester,
  RowsRig rig,
  String title,
) async {
  final confirm = find.text(rig.l10n.libraryFavoriteRemove);
  await waitUntil(
    tester,
    () => confirm.evaluate().isNotEmpty,
    'the unfavorite confirmation dialog for "$title"',
  );
  await tester.tap(confirm);
  await waitUntil(
    tester,
    () => find.text(rig.l10n.libraryUnfavoriteTitleOne).evaluate().isEmpty,
    'the unfavorite dialog for "$title" to close',
  );
  await settleFor(tester, 300);
}
