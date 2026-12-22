import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart' show FocusManager, FocusHighlightMode;
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/online/ui/detail/online_album_page.dart';
import 'package:hilody/src/online/ui/detail/online_artist_page.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../library/ui/info/song_info_harness.dart' show link;
import '../library/ui/info/song_info_online_rig.dart' show focusName;
import '../library/ui/info/song_info_online_support.dart' show watchClipboard;
import '../support/icon_button_finders.dart';
import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/async_settle.dart' show settleIo;
import 'online_song_info_driver.dart';
import 'online_song_info_support.dart';

/// The song info of an online song opened from Favorites, in the real app
/// (router, shells, database rows, plugin rows and the app's own port): the
/// links reach the plugin's pages and Back returns to the list.

/// Text inside the open song info (the list below shows the same names).
Finder _inInfo(String text) => find.descendant(
  of: find.byType(KOverlayPageScope),
  matching: find.text(text),
);

void main() {
  for (final wide in [false, true]) {
    final shell = wide ? 'desktop' : 'phone';

    group('$shell: song info of an online song from Favorites', () {
      testWidgets('the artist link opens the plugin page with the name, '
          'Back returns to the list where it was', (tester) async {
        final app = await pumpSongInfoApp(tester, wide: wide);
        final row = await app.install();
        await app.seedFavorites(row);
        await app.openFavorites();
        final at = await scrollToSong(tester, app.rig, songTitle);
        expect(at, greaterThan(0), reason: 'the list is scrolled');

        await openInfoFromMenu(tester, app.rig, songTitle);
        expect(find.byType(KOverlayPageScope), findsOneWidget);
        expect(
          find.byType(KMenuActionBar, skipOffstage: false),
          findsOneWidget,
          reason: 'menu below',
        );
        await tester.tap(link('Drake'));
        await tester.pumpAndSettle();

        expect(find.byType(KOverlayPageScope), findsNothing);
        expect(
          find.byType(KMenuActionBar, skipOffstage: false),
          findsNothing,
          reason: 'menu closed',
        );
        expect(app.rig.pushed, [OnlineLocations.artist(app.installId, 'a1')]);
        final page = tester.widget<OnlineArtistPage>(app.rig.artistPage);
        expect(page.nameHint, 'Drake');
        expect(page.installId, app.installId);

        await app.rig.back();
        expect(app.rig.artistPage, findsNothing);
        expect(app.rig.pushed, isEmpty);
        expect(app.rig.favoritesPage, findsOneWidget);
        expect(find.byType(KOverlayPageScope), findsNothing);
        expect(find.byType(KMenuActionBar, skipOffstage: false), findsNothing);
        expect(listOffset(tester, app.rig), at, reason: 'scroll position kept');
        app.expectQuiet();
        await unmountApp(tester);
      });

      testWidgets('the album link opens the plugin page; one that cannot '
          'load says the album\'s name', (tester) async {
        final app = await pumpSongInfoApp(
          tester,
          wide: wide,
          browse: AlbumDown(),
        );
        final row = await app.install();
        await app.seedFavorites(row);
        await app.openFavorites();
        final at = await scrollToSong(tester, app.rig, songTitle);

        await openInfoFromMenu(tester, app.rig, songTitle);
        await tester.tap(link(songAlbum));
        await tester.pumpAndSettle();

        expect(app.rig.pushed, [OnlineLocations.album(app.installId, 'al1')]);
        expect(
          tester.widget<OnlineAlbumPage>(app.rig.albumPage).nameHint,
          songAlbum,
        );
        expect(
          find.descendant(
            of: app.rig.albumPage,
            matching: find.textContaining(songAlbum),
          ),
          findsOneWidget,
          reason: 'the page that cannot load still says the album',
        );
        await app.rig.back();
        expect(app.rig.pushed, isEmpty);
        expect(listOffset(tester, app.rig), at);
        await unmountApp(tester);
      });

      testWidgets('opening the info runs no plugin and makes no request', (
        tester,
      ) async {
        final app = await pumpSongInfoApp(tester, wide: wide);
        final row = await app.install();
        await app.seedFavorites(row);
        await app.openFavorites();
        await scrollToSong(tester, app.rig, songTitle);
        await openInfoFromMenu(tester, app.rig, songTitle);
        expect(link('Drake'), findsOneWidget, reason: 'the info is open');
        app.expectQuiet();
        await unmountApp(tester);
      });

      testWidgets('plugin removed while the info is open: the notice, plain '
          'names, the link still copies; installed again from the same '
          'repository the links come back', (tester) async {
        final app = await pumpSongInfoApp(tester, wide: wide);
        final copied = watchClipboard(tester);
        final row = await app.install();
        await app.seedFavorites(row);
        await app.openFavorites();
        await scrollToSong(tester, app.rig, songTitle);
        await openInfoFromMenu(tester, app.rig, songTitle);
        expect(link('Drake'), findsOneWidget);
        expect(link(songAlbum), findsOneWidget);
        expect(find.text('Plugin Audius removed'), findsNothing);

        await app.remove();
        expect(find.text('Plugin Audius removed'), findsOneWidget);
        expect(link('Drake'), findsNothing);
        expect(link(songAlbum), findsNothing);
        expect(_inInfo(songArtists), findsOneWidget, reason: 'plain names');
        expect(_inInfo(songAlbum), findsOneWidget);
        await tester.tap(byIconButton('Copy link'));
        await tester.pump();
        expect(copied, [songLink]);

        await app.install();
        expect(find.text('Plugin Audius removed'), findsNothing);
        expect(link('Drake'), findsOneWidget);
        expect(link('Future'), findsOneWidget);
        expect(link(songAlbum), findsOneWidget);
        await unmountApp(tester);
      });

      testWidgets('plugin installed again from a file with other hosts: no '
          'pages of the new package, the link is judged by its own host', (
        tester,
      ) async {
        final app = await pumpSongInfoApp(tester, wide: wide);
        final copied = watchClipboard(tester);
        final row = await app.install();
        await app.seedFavorites(row);
        await app.openFavorites();
        await scrollToSong(tester, app.rig, songTitle);
        await openInfoFromMenu(tester, app.rig, songTitle);
        expect(link('Drake'), findsOneWidget);

        await app.remove();
        await app.install(
          source: fileSource,
          hosts: const ['other.example.org'],
        );
        expect(find.text('Plugin Audius removed'), findsOneWidget);
        expect(link('Drake'), findsNothing);
        expect(link(songAlbum), findsNothing);
        expect(_inInfo(songLink), findsOneWidget);
        await tester.tap(byIconButton('Copy link'));
        await tester.pump();
        expect(copied, [songLink]);
        await unmountApp(tester);
      });

      testWidgets('a plugin page opened from the info leaves when the plugin '
          'is removed in Settings, back at Favorites', (tester) async {
        final app = await pumpSongInfoApp(tester, wide: wide);
        final row = await app.install();
        await app.seedFavorites(row);
        await app.openFavorites();
        await scrollToSong(tester, app.rig, songTitle);
        await openInfoFromMenu(tester, app.rig, songTitle);
        await tester.tap(link('Drake'));
        await tester.pumpAndSettle();
        expect(app.rig.artistPage, findsOneWidget);

        await app.rig.go('/settings');
        await app.remove();
        await app.rig.leaveTab();
        expect(app.rig.hiddenArtistPages, findsOneWidget, reason: 'waits');
        await app.rig.returnToPlaylists();

        expect(app.rig.artistPage, findsNothing);
        expect(app.rig.pushed, isEmpty);
        expect(app.rig.favoritesPage, findsOneWidget);
        expect(find.text(songTitle), findsOneWidget, reason: 'same place');
        await unmountApp(tester);
      });
    });
  }

  testWidgets('desktop: Alt+Enter on an online song opens its info with the '
      'keyboard focus, a click on the menu header does not', (tester) async {
    final app = await pumpSongInfoApp(tester, wide: true);
    final row = await app.install();
    final id = await app.seedFavorites(row);
    await app.openFavorites();
    await scrollToSong(tester, app.rig, songTitle);

    app.container.read(librarySelectionProvider.notifier).toggle(id);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await settleIo(tester, rounds: 4, andSettle: true);
    expect(find.byType(KOverlayPageScope), findsOneWidget);
    expect(link('Drake'), findsOneWidget, reason: 'the info of this song');
    expect(focusName(), isNot(anyOf('none', 'other')));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(KOverlayPageScope), findsNothing);
    app.container.read(librarySelectionProvider.notifier).clear();
    await tester.pump();

    await openInfoFromMenu(tester, app.rig, songTitle, mouse: true);
    expect(link('Drake'), findsOneWidget);
    // A page opened with the mouse hides focus highlights (ModalFocusPolicy),
    // and nothing holds the focus either.
    expect(FocusManager.instance.highlightMode, FocusHighlightMode.touch);
    expect(focusName(), anyOf('none', 'other'), reason: 'no focus ring');
    await unmountApp(tester);
  });
}
