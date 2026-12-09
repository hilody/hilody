import 'package:flutter_test/flutter_test.dart';

import '../support/bottom_bar_finders.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'online_page_swipe_support.dart';

/// The plugin of an online page goes (removed, locked by the Free rule) while
/// the user leaves it with the Back swipe from the left edge. See
/// `online_page_swipe_support.dart`; stacked pages, a finger still inside the
/// slop, the song info and the desktop history are in
/// `online_page_swipe_pages_test.dart`.
void main() {
  group('phone: the plugin goes while the finger holds the page', () {
    for (final gone in Gone.values) {
      for (final release in Release.values) {
        testWidgets('${gone.name}, then ${release.name}', (tester) async {
          await heldScenario(tester, wide: false, gone: gone, release: release);
        }, variant: phones);
      }
    }
  });

  group('phone: animations off', () {
    for (final release in Release.values) {
      testWidgets('removed, then ${release.name}', (tester) async {
        await heldScenario(
          tester,
          wide: false,
          gone: Gone.removed,
          release: release,
          noAnimations: true,
        );
      }, variant: phones);
    }

    testWidgets('locked, then let go before half', (tester) async {
      await heldScenario(
        tester,
        wide: false,
        gone: Gone.locked,
        release: Release.letGo,
        noAnimations: true,
      );
    }, variant: phones);
  });

  group('phone: the plugin comes back before the release', () {
    testWidgets('the page stays and works', (tester) async {
      final rig = await stackOnFavorites(tester, wide: false);
      final navigator = navigatorOf(tester);
      final (finger, width) = await holdPage(tester);

      await rig.setInstalledNoSettle(false);
      await frames(tester);
      await rig.setInstalledNoSettle(true);
      await frames(tester);
      await endSwipe(finger, width, Release.letGo);
      await runScheduled(tester);
      await tester.pump(const Duration(seconds: 2));

      expect(rig.artistPage, findsOneWidget);
      expect(rig.pushed, [artistPath]);
      expect(rig.base, favoritesPath);
      expect(navigator.userGestureInProgress, isFalse);
      expect(tester.takeException(), isNull);

      // It still answers the finger: a second swipe leaves it.
      final (second, secondWidth) = await holdPage(tester);
      await endSwipe(second, secondWidth, Release.complete);
      await runScheduled(tester);
      await expectGone(tester, rig, navigator);
      await unmountApp(tester);
    }, variant: phones);
  });

  group('phone: a second finger switches the tab while the page is held', () {
    testWidgets('the hidden page waits and leaves when its tab is back', (
      tester,
    ) async {
      final rig = await stackOnFavorites(tester, wide: false);
      final navigator = navigatorOf(tester);
      final (finger, width) = await holdPage(tester);
      await rig.setInstalledNoSettle(false);
      await frames(tester);
      // A second finger taps the Library tab of the dock.
      final tab = await tester.startGesture(
        tester.getCenter(bottomBarButton('Library')),
        pointer: 2,
      );
      await tab.up();
      await tester.pump();
      await tester.pump();
      await endSwipe(finger, width, Release.letGo);
      await runScheduled(tester);

      final shown = rig.base;
      expect(shown, isNot(favoritesPath), reason: 'another tab is shown');
      expect(rig.hiddenArtistPages, findsOneWidget, reason: 'waits, hidden');
      expect(rig.artistPage, findsNothing);
      expect(navigator.userGestureInProgress, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
      expect(rig.base, shown, reason: 'the shown tab is untouched');
      expect(rig.hiddenArtistPages, findsOneWidget);

      await rig.returnToPlaylists();
      await runScheduled(tester);
      await expectGone(tester, rig, navigator);
      await unmountApp(tester);
    }, variant: phones);
  });

  group('wide shell on a phone platform', () {
    testWidgets('removed, then completed', (tester) async {
      await heldScenario(
        tester,
        wide: true,
        gone: Gone.removed,
        release: Release.complete,
      );
    }, variant: phones);

    testWidgets('locked, then cancelled', (tester) async {
      await heldScenario(
        tester,
        wide: true,
        gone: Gone.locked,
        release: Release.cancel,
      );
    }, variant: phones);

    testWidgets('animations off, finger back at its start', (tester) async {
      await heldScenario(
        tester,
        wide: true,
        gone: Gone.removed,
        release: Release.backAtStart,
        noAnimations: true,
      );
    }, variant: phones);

    testWidgets('two dead pages, completed', (tester) async {
      await heldScenario(
        tester,
        wide: true,
        gone: Gone.removed,
        release: Release.complete,
        pages: 2,
      );
    }, variant: phones);
  });
}
