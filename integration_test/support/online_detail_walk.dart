import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/ui/rows/online_favorite_button.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'online_detail_rig.dart';
import 'online_detail_runner.dart';
import 'online_detail_steps.dart';

/// Opens the album shelf card of the source root, as a user does. Prints
/// `MEASURE card_to_page_ms` (card tap to the first track row on screen).
Future<void> _openAlbumFromCard(WidgetTester tester, DetailShots shot) async {
  await pumpUntilFound(tester, find.text('Album mới'));
  await shot('00-root');
  final started = Stopwatch()..start();
  await tester.tap(find.text('After Hours').first);
  await pumpUntilFound(tester, find.text('Too Late'));
  // ignore: avoid_print
  print(
    'MEASURE ${shot.shell.name} card_to_page_ms=${started.elapsedMilliseconds}',
  );
  await pumpFor(tester, 600);
}

/// The walk of the happy path: album page from a card, play a row, ♥, row
/// menu, card menu, the page's ⋮ and the immediate save with undo, the artist
/// page from the chip, Radio, copy link, and the way back.
Future<void> walkDetailPages(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
) async {
  final shot = DetailShots(tester, shell, b);
  final rig = await openDetailRig(tester, shell, b);
  await _openAlbumFromCard(tester, shot);
  expect(rig.runs('music.album'), 1);
  await shot('10-album');

  // A row tap plays the whole album from that row.
  final tapped = Stopwatch()..start();
  await tester.tap(find.text('Too Late'));
  await pumpUntilFound(tester, find.byType(OnlineFavoriteButton));
  expect(rig.play.calls, hasLength(1));
  // ignore: avoid_print
  print('MEASURE ${shell.name} row_to_play_ms=${tapped.elapsedMilliseconds}');
  expect(rig.play.calls.single.tapped, 1);
  expect(rig.play.calls.single.cards, hasLength(14));
  await pumpFor(tester, 400);
  // The tapped row is the one marked as playing (the wave replaces its number).
  expect(
    find.byWidgetPredicate((w) => w is KMediaCard && w.current),
    findsOneWidget,
  );
  await shot('11-album-playing');

  // ♥ on a row routes through favoriteAndSay -> favoritesControllerProvider
  // and libraryMembershipProvider.
  await tester.tap(find.byType(OnlineFavoriteButton).at(2));
  await pumpFor(tester, 400);
  expect(rig.favorite.calls.single.favorite, isTrue);
  expect(rig.favorite.has(rig.favorite.calls.single.id), isTrue);
  expect(rig.favorite.inLibrary(rig.favorite.calls.single.id), isTrue);
  await shot('12-album-favourite');

  // Song menu through the row's ⋮.
  await tester.tap(find.byType(KMoreButton).at(2));
  await pumpFor(tester, 600);
  await shot('13-song-menu');
  await closeOverlay(tester, find.text(l10n.onlineMenuCopyLink));

  // Song menu through the long press / right click.
  await openContextMenu(tester, shot, find.text('Hardest To Love'));
  await shot('14-song-menu-context');
  await closeOverlay(tester, find.text(l10n.onlineMenuCopyLink));

  // Hero buttons (back at the top of the page): Radio plays the seed and the related tracks.
  await scrollPage(tester, 4000);
  await openPageMenu(tester);
  await tester.tap(find.text(l10n.onlinePageRadio));
  await pumpFor(tester, 800);
  expect(rig.runs('music.related'), 1);
  await shot('15-radio');

  // Copy link.
  await openPageMenu(tester);
  await tester.tap(find.text(l10n.onlineMenuCopyLink));
  await pumpFor(tester, 500);
  expect(rig.clipboard, isNotEmpty);
  // The "copied" toast leaves before the sheet it would cover opens.
  await pumpFor(tester, 5000);
  await shot('16-copy-link');

  // The page's ⋮, then the immediate save with its undo.
  await openPageMenu(tester);
  await shot('17-add-to-menu');
  await tester.tap(find.text(l10n.libraryMenuAdvanced));
  await pumpFor(tester, 600);
  await tester.tap(find.text(l10n.onlineSaveAsNewPlaylist));
  await pumpFor(tester, 800);
  expect(rig.saver.saved, hasLength(1));
  expect(rig.saver.saved.single.ids, hasLength(14));
  await shot('18-saved-snackbar');
  await tester.tap(find.text(l10n.libraryMenuUndo));
  await pumpFor(tester, 600);
  expect(rig.saver.undone, hasLength(1));
  // The undo toast leaves before the shelf below is used.
  await pumpFor(tester, 5000);

  // Card menu of an album card in the shelf below the rows.
  await scrollPage(tester, -4000);
  await openContextMenu(tester, shot, find.text('Dawn FM'));
  await shot('19-card-menu-album');
  await closeOverlay(tester, find.text(l10n.onlineSaveAsPlaylist));

  // The artist page through the chip under the title.
  await scrollPage(tester, 4000);
  await tester.tap(find.text('The Weeknd').first);
  for (var i = 0; i < 100 && rig.runs('music.artist') == 0; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await pumpFor(tester, 1000);
  expect(rig.runs('music.artist'), 1);
  await shot('20-artist');
  await tester.tap(iconTip(l10n.libraryShuffle));
  await pumpFor(tester, 500);
  expect(rig.play.calls.last.shuffle, isTrue);
  await scrollPage(tester, -900);
  await shot('21-artist-shelves');
  await openContextMenu(tester, shot, find.text('Ed Sheeran'));
  await shot('22-card-menu-artist');
  await closeOverlay(tester, find.text(l10n.onlineMenuCopyLink));

  // Back to the album page; "Đi tới nghệ sĩ" of a row opens the page of that
  // very artist, so its title is the artist named on the row.
  rig.router.pop();
  await pumpFor(tester, 700);
  await scrollPage(tester, -4000);
  final title = await goToArtistFromRowMenu(
    tester,
    songRows.at(2),
    'The Weeknd',
  );
  expect(title?.toLowerCase(), 'the weeknd');
  await shot('23-go-to-artist');
  rig.router.pop();
  await pumpFor(tester, 700);

  // Back goes album, source page.
  rig.router.pop();
  await pumpFor(tester, 700);
  expect(
    rig.router.routerDelegate.currentConfiguration.last.matchedLocation,
    '/online',
  );
}

/// One whole-page state of the album page (and of the artist page when
/// [artist]).
Future<void> detailState(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
  String name,
  DetailVariant variant, {
  bool artist = false,
  List<String> configMissing = const [],
  double textScale = 1,
}) async {
  final shot = DetailShots(tester, shell, b);
  final rig = await openDetailRig(
    tester,
    shell,
    b,
    variant: variant,
    configMissing: configMissing,
    textScale: textScale,
  );
  await pushDetail(
    tester,
    rig,
    artist ? OnlineCardKind.artist : OnlineCardKind.album,
    artist ? 'art-0' : 'alb-0',
    artist ? 'The Weeknd' : 'After Hours',
  );
  await pumpFor(tester, 1200);
  await shot(name);
}
