import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/shell/ui/desktop_top_bar.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../library/ui/info/song_info_harness.dart' show link;
import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/icon_button_finders.dart';
import '../support/timed_finger.dart';
import 'online_over_tabs_support.dart';
import 'online_page_swipe_support.dart';
import 'online_song_info_driver.dart';
import 'online_song_info_support.dart';

/// Back swipe on online pages in the cases around the plugin test: two dead
/// pages stacked, a finger still inside the slop, pages opened from the song
/// info, and the desktop history after a swipe.
void main() {
  group('phone: two dead pages stacked', () {
    for (final release in [Release.complete, Release.letGo]) {
      testWidgets('album over artist, ${release.name}', (tester) async {
        await heldScenario(
          tester,
          wide: false,
          gone: Gone.removed,
          release: release,
          pages: 2,
        );
      }, variant: phones);
    }
  });

  group('phone: the finger is not past the slop yet', () {
    testWidgets('removed first, then the finger moves on and lifts', (
      tester,
    ) async {
      final rig = await stackOnFavorites(tester, wide: false);
      final navigator = navigatorOf(tester);
      final left = tester.getTopLeft(topGround).dx;
      final width = tester.getSize(topGround).width;
      final finger = await TimedFinger.down(tester, left + 20);
      await finger.move(4, steps: 1);
      expect(
        navigator.userGestureInProgress,
        isFalse,
        reason: 'not a drag yet',
      );

      await rig.setInstalledNoSettle(false);
      await frames(tester, 8);
      await finger.move(width * 0.5);
      await finger.up();
      await runScheduled(tester);
      await expectGone(tester, rig, navigator);
      await unmountApp(tester);
    }, variant: phones);
  });

  group('phone: the plugin goes during the settle-out', () {
    testWidgets('removed during the settle-out of a completed release', (
      tester,
    ) async {
      final rig = await stackOnFavorites(tester, wide: false);
      final navigator = navigatorOf(tester);
      final (finger, width) = await holdPage(tester);
      await endSwipe(finger, width, Release.complete);
      await frames(tester, 2);
      expect(navigator.userGestureInProgress, isTrue, reason: 'settling out');

      await rig.setInstalledNoSettle(false);
      await runScheduled(tester);
      await expectGone(tester, rig, navigator);
      await unmountApp(tester);
    }, variant: phones);
  });

  for (final wide in [false, true]) {
    final shell = wide ? 'desktop' : 'phone';

    group('$shell: pages opened from the song info', () {
      for (final (name, text, location) in [
        ('artist', 'Drake', OnlineLocations.artist),
        ('album', songAlbum, OnlineLocations.album),
      ]) {
        testWidgets('the $name page swiped away returns to Favorites', (
          tester,
        ) async {
          final app = await pumpSongInfoApp(tester, wide: wide);
          final row = await app.install();
          await app.seedFavorites(row);
          await app.openFavorites();
          final at = await scrollToSong(tester, app.rig, songTitle);
          await openInfoFromMenu(tester, app.rig, songTitle);
          await tester.tap(link(text));
          await tester.pumpAndSettle();
          final id = name == 'artist' ? 'a1' : 'al1';
          expect(app.rig.pushed, [location(app.installId, id)]);
          final navigator = navigatorOf(tester);

          final (finger, width) = await holdPage(tester);
          await endSwipe(finger, width, Release.complete);
          await runScheduled(tester);
          await app.settle();

          // What the Back button does (song_info_test): the page is gone, the
          // info and its menu stay closed, Favorites is where it was.
          expect(app.rig.hiddenArtistPages, findsNothing);
          expect(app.rig.hiddenAlbumPages, findsNothing);
          expect(app.rig.pushed, isEmpty);
          expect(app.rig.base, favoritesPath, reason: 'not the Online tab');
          expect(app.rig.favoritesPage, findsOneWidget);
          expect(find.byType(KOverlayPageScope), findsNothing);
          expect(
            find.byType(KMenuActionBar, skipOffstage: false),
            findsNothing,
          );
          expect(listOffset(tester, app.rig), at, reason: 'scroll kept');
          expect(navigator.userGestureInProgress, isFalse);
          expect(tester.takeException(), isNull);
          app.expectQuiet();
          await unmountApp(tester);
        }, variant: phones);
      }
    });
  }

  group('desktop history', () {
    String place(OverTabsRig r) => '${r.base} ${r.pushed}';
    bool canGoBack(WidgetTester t) =>
        t.widget<DesktopTopBar>(find.byType(DesktopTopBar)).history.canGoBack;

    /// Presses the top bar Back until it is off; the places seen, the first
    /// being the one before the first press.
    Future<List<String>> backToStart(WidgetTester t, OverTabsRig r) async {
      final seen = [place(r)];
      for (var i = 0; i < 20 && canGoBack(t); i++) {
        await r.back();
        seen.add(place(r));
      }
      return seen;
    }

    // The rule today, from the page's own arrow (the page closes by itself,
    // as a swipe closes it): Favorites without the page, then one Back to the
    // start. Forward is checked twice below: the first goes to Favorites, the
    // second reopens the page (NavHistory keeps the forward entry after a pop).
    final rule = ['/playlists/favorites []', '/ []'];

    // Forward with the plugin installed: Favorites, then the page opens again.
    final reopens = [
      '/playlists/favorites []',
      '/playlists/favorites [$artistPath]',
    ];

    // Known limit: with the source removed, the second Forward spends its
    // press on the page of that source, which opens and leaves again at once,
    // so the place does not change (Forward can stop at a removed source).
    final stopsAtRemoved = [
      '/playlists/favorites []',
      '/playlists/favorites []',
    ];

    Future<void> expectRule(
      WidgetTester tester,
      Future<void> Function(OverTabsRig) leave, {
      List<String>? forward,
      bool removedAfter = false,
    }) async {
      forward ??= reopens;
      final rig = await pumpOverTabs(tester, wide: true);
      await rig.go(favoritesPath);
      await rig.pushArtist();
      await leave(rig);
      expect(rig.pushed, isEmpty);
      expect(rig.base, favoritesPath);
      expect(rig.favoritesPage, findsOneWidget);
      final seen = await backToStart(tester, rig);
      expect(seen, rule, reason: 'Back after the page left');
      expect(canGoBack(tester), isFalse);
      if (removedAfter) await rig.setInstalled(false);
      final seenForward = <String>[];
      for (var i = 0; i < 2; i++) {
        await tester.tap(byIconButton('Forward').first);
        await tester.pumpAndSettle();
        seenForward.add(place(rig));
      }
      expect(seenForward, forward, reason: 'Forward twice');
      await unmountApp(tester);
    }

    testWidgets('the page closed by its arrow', (tester) async {
      await expectRule(tester, (rig) async {
        rig.router.pop();
        await tester.pumpAndSettle();
      });
    }, variant: phones);

    testWidgets('the page swiped away: Back and Forward match the arrow', (
      tester,
    ) async {
      await expectRule(tester, (rig) async {
        final (finger, width) = await holdPage(tester);
        await endSwipe(finger, width, Release.complete);
        await runScheduled(tester);
      });
    }, variant: phones);

    testWidgets('the page swiped away after its plugin went', (tester) async {
      await expectRule(tester, (rig) async {
        final (finger, width) = await holdPage(tester);
        await rig.setInstalledNoSettle(false);
        await endSwipe(finger, width, Release.complete);
        await runScheduled(tester);
      }, forward: stopsAtRemoved);
    }, variant: phones);

    testWidgets('Back pressed with the page open: the same', (tester) async {
      await expectRule(tester, (rig) => rig.back());
    }, variant: phones);

    for (final (name, leave) in [
      (
        'arrow',
        (OverTabsRig rig, WidgetTester t) async {
          rig.router.pop();
          await t.pumpAndSettle();
        },
      ),
      (
        'swipe',
        (OverTabsRig rig, WidgetTester t) async {
          final (finger, width) = await holdPage(t);
          await endSwipe(finger, width, Release.complete);
          await runScheduled(t);
        },
      ),
    ]) {
      testWidgets('removed after the $name: Forward twice', (tester) async {
        await expectRule(
          tester,
          (rig) => leave(rig, tester),
          removedAfter: true,
          forward: stopsAtRemoved,
        );
      }, variant: phones);
    }
  });
}
