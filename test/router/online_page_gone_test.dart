import 'package:flutter/widgets.dart'
    show Navigator, NavigatorState, Offset, Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_ids.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:material_ui/material_ui.dart' show AlertDialog, showDialog;

import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'online_over_tabs_support.dart';

/// An online page whose plugin goes away (removed, or locked by the Free
/// rule) goes back to the page below it, in the tab it was opened from. It
/// never moves the user to the Trực tuyến tab, never pops anything else
/// (a dialog, a page above the shell), and a hidden tab leaves only when it
/// is shown again.
final _favorites = LibraryLocations.playlist(PlaylistUids.favorites);
final _artist = OnlineLocations.artist(sourceId, 'art-1');
final _album = OnlineLocations.album(sourceId, 'alb-1');

void main() {
  for (final wide in [false, true]) {
    final shell = wide ? 'desktop' : 'phone';

    group('$shell: pages over Favorites', () {
      testWidgets('one page leaves to Favorites when the plugin is removed', (
        tester,
      ) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go(_favorites);
        await rig.pushArtist();
        expect(rig.pushed, [_artist]);

        await rig.setInstalled(false);
        expect(rig.artistPage, findsNothing);
        expect(rig.base, _favorites);
        expect(rig.pushed, isEmpty);
        expect(rig.favoritesPage, findsOneWidget);
        await unmountApp(tester);
      });

      testWidgets('two stacked pages both leave, to Favorites', (tester) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go(_favorites);
        await rig.pushArtist();
        await rig.pushAlbum();
        expect(rig.pushed, [_artist, _album]);

        await rig.setInstalled(false);
        expect(rig.artistPage, findsNothing);
        expect(rig.albumPage, findsNothing);
        expect(rig.base, _favorites);
        expect(rig.pushed, isEmpty);
        expect(rig.favoritesPage, findsOneWidget);
        await unmountApp(tester);
      });

      testWidgets('a locked source leaves the same way', (tester) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go(_favorites);
        await rig.pushArtist();

        await rig.setLocked(true);
        expect(rig.artistPage, findsNothing);
        expect(rig.base, _favorites);
        expect(rig.pushed, isEmpty);
        expect(rig.favoritesPage, findsOneWidget);
        await unmountApp(tester);
      });

      testWidgets('a hidden tab leaves when it is shown again', (tester) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go(_favorites);
        await rig.pushArtist();
        await rig.pushAlbum();
        await rig.leaveTab();

        // Removed while another tab is shown ("in Settings"): nothing moves.
        await rig.setInstalled(false);
        expect(rig.base, '/');
        // Still stacked, hidden: it has not left behind the user's back.
        expect(rig.hiddenArtistPages, findsOneWidget);
        expect(rig.hiddenAlbumPages, findsOneWidget);

        await rig.returnToPlaylists();
        expect(rig.artistPage, findsNothing);
        expect(rig.albumPage, findsNothing);
        expect(rig.base, _favorites);
        expect(rig.pushed, isEmpty);
        expect(rig.favoritesPage, findsOneWidget);
        await unmountApp(tester);
      });

      testWidgets('a plugin installed again before the tab is shown keeps '
          'the page', (tester) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go(_favorites);
        await rig.pushArtist();
        await rig.leaveTab();

        await rig.setInstalled(false);
        await rig.setInstalled(true);
        await rig.returnToPlaylists();
        expect(rig.base, _favorites);
        expect(rig.pushed, [_artist]);
        expect(rig.artistPage, findsOneWidget);
        await unmountApp(tester);
      });

      testWidgets('a dialog on top stays; the page leaves when it closes', (
        tester,
      ) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go(_favorites);
        await rig.pushArtist();
        final context = tester.element(rig.artistPage);
        showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(title: Text('a dialog')),
        );
        await tester.pumpAndSettle();
        expect(find.text('a dialog'), findsOneWidget);

        await rig.setInstalled(false);
        expect(find.text('a dialog'), findsOneWidget);
        expect(rig.artistPage, findsOneWidget);
        expect(rig.pushed, [_artist]);

        await tester.tapAt(const Offset(2, 2)); // the barrier closes it
        await tester.pumpAndSettle();
        expect(find.text('a dialog'), findsNothing);
        expect(rig.artistPage, findsNothing);
        expect(rig.base, _favorites);
        expect(rig.pushed, isEmpty);
        expect(rig.favoritesPage, findsOneWidget);
        await unmountApp(tester);
      });

      testWidgets('a page already waiting under a dialog stays while its tab '
          'is hidden and leaves when the tab is shown', (tester) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go(_favorites);
        await rig.pushArtist();
        showDialog<void>(
          context: tester.element(rig.artistPage),
          builder: (_) => const AlertDialog(title: Text('a dialog')),
        );
        await tester.pumpAndSettle();

        // The page is built and waiting for the dialog; then its tab goes.
        await rig.setInstalled(false);
        expect(rig.artistPage, findsOneWidget);
        rig.router.go('/');
        await tester.pumpAndSettle();
        expect(rig.hiddenArtistPages, findsOneWidget);

        // The dialog closes while the tab is hidden: the page does not leave.
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
        expect(find.text('a dialog'), findsNothing);
        expect(rig.hiddenArtistPages, findsOneWidget);

        await rig.returnToPlaylists();
        expect(rig.hiddenArtistPages, findsNothing);
        expect(rig.base, _favorites);
        expect(rig.pushed, isEmpty);
        expect(rig.favoritesPage, findsOneWidget);
        await unmountApp(tester);
      });

      testWidgets('a page above the shell stays; the page leaves when it '
          'closes', (tester) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go(_favorites);
        await rig.pushArtist();
        await rig.push(coverPagePath);
        expect(find.text(coverPageText), findsOneWidget);

        await rig.setInstalled(false);
        expect(find.text(coverPageText), findsOneWidget);
        expect(rig.pushed, [_artist, coverPagePath]);
        expect(rig.hiddenArtistPages, findsOneWidget);

        rig.router.pop();
        await tester.pumpAndSettle();
        expect(find.text(coverPageText), findsNothing);
        expect(rig.artistPage, findsNothing);
        expect(rig.base, _favorites);
        expect(rig.pushed, isEmpty);
        expect(rig.favoritesPage, findsOneWidget);
        await unmountApp(tester);
      });
    });

    group('$shell: a back gesture is running on the page', () {
      NavigatorState navigatorOf(WidgetTester tester, OverTabsRig rig) =>
          Navigator.of(tester.element(rig.artistPage));

      testWidgets('a cancelled gesture: the page leaves after it, once', (
        tester,
      ) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go(_favorites);
        await rig.pushArtist();
        final navigator = navigatorOf(tester, rig);

        navigator.didStartUserGesture();
        expect(navigator.userGestureInProgress, isTrue);
        await rig.setInstalledNoSettle(false);
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        // Not taken off the screen under the finger.
        expect(rig.artistPage, findsOneWidget);
        expect(rig.pushed, [_artist]);

        navigator.didStopUserGesture();
        await tester.pumpAndSettle();
        expect(rig.artistPage, findsNothing);
        expect(rig.base, _favorites);
        expect(rig.pushed, isEmpty);
        expect(rig.favoritesPage, findsOneWidget);
        await unmountApp(tester);
      });

      testWidgets('a completed gesture: exactly one page is gone', (
        tester,
      ) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go(_favorites);
        await rig.pushArtist();
        final navigator = navigatorOf(tester, rig);

        navigator.didStartUserGesture();
        await rig.setInstalledNoSettle(false);
        await tester.pump(const Duration(milliseconds: 50));
        // The finger lets go past the threshold: the page is popped.
        navigator.pop();
        navigator.didStopUserGesture();
        await tester.pumpAndSettle();
        expect(rig.artistPage, findsNothing);
        // Favorites is still there: nothing else was popped with it.
        expect(rig.base, _favorites);
        expect(rig.pushed, isEmpty);
        expect(rig.favoritesPage, findsOneWidget);
        await unmountApp(tester);
      });
    });

    group('$shell: inside the Trực tuyến tab', () {
      testWidgets('a page over the root leaves to the root', (tester) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go('/online');
        await rig.pushArtist();
        expect(rig.pushed, [_artist]);

        await rig.setInstalled(false);
        expect(rig.artistPage, findsNothing);
        expect(rig.base, '/online');
        expect(rig.onlineRoot, findsOneWidget);
        await unmountApp(tester);
      });

      testWidgets('a link opened with nothing below goes to the root', (
        tester,
      ) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go(_artist);
        expect(rig.artistPage, findsOneWidget);
        expect(rig.pushed, isEmpty);

        await rig.setInstalled(false);
        expect(rig.artistPage, findsNothing);
        expect(rig.base, '/online');
        expect(rig.onlineRoot, findsOneWidget);
        await unmountApp(tester);
      });

      testWidgets('the root page itself has nothing below: it stays at the '
          'root, nothing is popped', (tester) async {
        final rig = await pumpOverTabs(tester, wide: wide, gatedRoot: true);
        await rig.go('/online');
        expect(rig.onlineRoot, findsOneWidget);

        await rig.setInstalled(false);
        expect(tester.takeException(), isNull);
        expect(rig.base, '/online');
        expect(rig.pushed, isEmpty);
        await unmountApp(tester);
      });

      testWidgets('a locked source goes to the root too', (tester) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go('/online');
        await rig.pushArtist();

        await rig.setLocked(true);
        expect(rig.artistPage, findsNothing);
        expect(rig.base, '/online');
        expect(rig.onlineRoot, findsOneWidget);
        await unmountApp(tester);
      });
    });
  }
}
