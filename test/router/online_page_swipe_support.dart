import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/widgets.dart' show Navigator, NavigatorState;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_ids.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart' show MediaQuery;

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/timed_finger.dart';
import 'online_over_tabs_support.dart';

/// Rigs for the tests of an online page left with the Back swipe: see
/// `online_page_swipe_test.dart`.
///
/// An online page whose plugin goes away (removed, or locked by the Free
/// rule) while the user is leaving it with the Back swipe from the left edge
/// (Android and iOS). The drags are real touches from the edge: the finger
/// holds the page, the plugin goes, and the finger completes, lets go or is
/// taken away. The page then leaves by itself, once, with nothing else popped
/// and the navigator taking touches again.
final phones = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

final favoritesPath = LibraryLocations.playlist(PlaylistUids.favorites);
final artistPath = OnlineLocations.artist(sourceId, 'art-1');
final albumPath = OnlineLocations.album(sourceId, 'alb-1');

enum Gone { removed, locked }

/// How the finger ends: past half, before half, taken away by the system, or
/// back at its start (the page already rests when it lets go).
enum Release { complete, letGo, cancel, backAtStart }

/// The page on top (the ground of the last route of the navigator).
Finder get topGround => find.byKey(KDetailPage.groundKey).last;

NavigatorState navigatorOf(WidgetTester tester) =>
    Navigator.of(tester.element(topGround));

Future<void> goAway(OverTabsRig rig, Gone gone) => switch (gone) {
  Gone.removed => rig.setInstalledNoSettle(false),
  Gone.locked => rig.setLockedNoSettle(true),
};

/// The finger goes down on the page's edge strip and holds [fraction] of the
/// page width. Returns it with that width.
Future<(TimedFinger, double)> holdPage(
  WidgetTester tester, {
  double fraction = 0.3,
}) async {
  final left = tester.getTopLeft(topGround).dx;
  final width = tester.getSize(topGround).width;
  final finger = await TimedFinger.down(tester, left + 20);
  await finger.move(width * fraction);
  return (finger, width);
}

Future<void> endSwipe(TimedFinger finger, double width, Release how) async {
  switch (how) {
    case Release.complete:
      await finger.move(width * 0.4);
      await finger.up();
    case Release.letGo:
      await finger.up();
    case Release.cancel:
      await finger.cancel();
    case Release.backAtStart:
      await finger.move(-width * 0.3);
      await finger.up();
  }
}

/// Runs the frames that are already scheduled, never a frame nothing asked
/// for (`pumpAndSettle` always runs its first one).
Future<void> runScheduled(WidgetTester tester) async {
  for (var i = 0; i < 600 && tester.binding.hasScheduledFrame; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(
    tester.binding.hasScheduledFrame,
    isFalse,
    reason: 'frames keep coming',
  );
}

Future<void> frames(WidgetTester tester, [int n = 3]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<OverTabsRig> pumpSwipeRig(
  WidgetTester tester, {
  required bool wide,
  bool noAnimations = false,
}) async {
  if (noAnimations) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  final rig = await pumpOverTabs(tester, wide: wide);
  if (noAnimations) {
    expect(
      MediaQuery.disableAnimationsOf(
        tester.element(find.byType(Navigator).first),
      ),
      isTrue,
    );
  }
  return rig;
}

/// Favorites with one online page over it, or two (an album over an artist).
Future<OverTabsRig> stackOnFavorites(
  WidgetTester tester, {
  required bool wide,
  int pages = 1,
  bool noAnimations = false,
}) async {
  final rig = await pumpSwipeRig(
    tester,
    wide: wide,
    noAnimations: noAnimations,
  );
  await rig.go(favoritesPath);
  await rig.pushArtist();
  if (pages == 2) await rig.pushAlbum();
  expect(rig.pushed, [artistPath, if (pages == 2) albumPath]);
  return rig;
}

/// Every page of the stack is gone and the page below is back and working.
Future<void> expectGone(
  WidgetTester tester,
  OverTabsRig rig,
  NavigatorState navigator,
) async {
  expect(rig.hiddenArtistPages, findsNothing);
  expect(rig.hiddenAlbumPages, findsNothing);
  expect(rig.pushed, isEmpty);
  expect(rig.base, favoritesPath);
  expect(
    rig.router.routerDelegate.currentConfiguration.matches,
    isNotEmpty,
    reason: 'the route of Favorites is still on the stack',
  );
  expect(rig.favoritesPage, findsOneWidget);
  expect(navigator.userGestureInProgress, isFalse);
  expect(tester.takeException(), isNull);
  // The navigator takes touches again: the page below is reachable.
  expect(rig.favoritesPage.hitTestable(), findsOneWidget);
  await tester.tap(rig.favoritesPage);
  await tester.pump();
  expect(tester.takeException(), isNull);
}

/// Opens one online page (two with [pages] = 2) over Favorites, holds the
/// top one with a finger, takes its plugin away ([gone]), lets the finger end
/// as [release] says and checks that every page left to Favorites.
Future<void> heldScenario(
  WidgetTester tester, {
  required bool wide,
  required Gone gone,
  required Release release,
  int pages = 1,
  bool noAnimations = false,
}) async {
  final rig = await stackOnFavorites(
    tester,
    wide: wide,
    pages: pages,
    noAnimations: noAnimations,
  );
  final navigator = navigatorOf(tester);
  final (finger, width) = await holdPage(tester);
  expect(navigator.userGestureInProgress, isTrue, reason: 'finger holds it');

  await goAway(rig, gone);
  await frames(tester);
  // Not taken off the screen under the finger.
  expect(pages == 2 ? rig.albumPage : rig.artistPage, findsOneWidget);
  expect(rig.pushed, [artistPath, if (pages == 2) albumPath]);
  expect(navigator.userGestureInProgress, isTrue);

  await endSwipe(finger, width, release);
  if (noAnimations) {
    expect(
      tester.binding.hasScheduledFrame,
      isTrue,
      reason: 'the release asks for a frame, the page leaves with it',
    );
  }
  await runScheduled(tester);
  await expectGone(tester, rig, navigator);
  await unmountApp(tester);
}
