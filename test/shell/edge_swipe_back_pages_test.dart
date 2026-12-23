import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/ai/ui/chat_return.dart' show routerTopPath;
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';
import '../support/bottom_bar_finders.dart';
import '../support/timed_finger.dart';

const _songs = '/library/songs';
const _album = '/library/albums/x';

/// Every sub-page of the app, as far as the real router can open it with the
/// test database: library detail, playlist, settings pages and plugin pages
/// (the online search pages have their own tests).
const _subPages = [
  _album,
  '/playlists/favorites',
  '/settings/library',
  '/settings/plugins',
];

final _phones = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

Finder get _ground => find.byKey(KDetailPage.groundKey);

Future<void> _quickSwipe(WidgetTester tester, {double from = 30}) async {
  final f = await TimedFinger.down(tester, from);
  await f.move(300, steps: 6, ms: 16);
  await f.up();
  await tester.pumpAndSettle();
}

Future<(ProviderContainer, GoRouter)> _open(
  WidgetTester tester, {
  double width = 400,
  double height = 800,
  NowPlaying nowPlaying = NowPlaying.none,
}) async {
  final c = await pumpHilodyApp(
    tester,
    width: width,
    height: height,
    nowPlaying: nowPlaying,
  );
  final router = c.read(routerProvider);
  router.go(_songs);
  await tester.pumpAndSettle();
  return (c, router);
}

Future<void> _push(WidgetTester tester, GoRouter router, String l) async {
  unawaited(router.push<Object?>(l));
  await tester.pumpAndSettle();
}

/// Runs [seconds] of frames: the Now Playing page never stops animating, so
/// it cannot be settled.
Future<void> _run(WidgetTester tester, {int seconds = 2}) async {
  for (var i = 0; i < seconds * 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

String _top(GoRouter router) => routerTopPath(router);

void main() {
  for (final location in _subPages) {
    testWidgets('$location leaves by a drag from the edge', (tester) async {
      final (_, router) = await _open(tester);
      await _push(tester, router, location);
      expect(_ground, findsOneWidget);
      await _quickSwipe(tester);
      expect(_ground, findsNothing);
      expect(_top(router), _songs);
      expect(tester.takeException(), isNull);
    }, variant: _phones);
  }

  testWidgets('a tab root does not leave', (tester) async {
    final (_, router) = await _open(tester);
    await _quickSwipe(tester);
    expect(_top(router), _songs);
    expect(tester.takeException(), isNull);
    // Let the page's own timers run out.
    await tester.pump(const Duration(seconds: 2));
  }, variant: _phones);

  testWidgets('a tab switched by a second finger while the page is held', (
    tester,
  ) async {
    final (_, router) = await _open(tester);
    await _push(tester, router, _album);
    final f = await TimedFinger.down(tester, 30);
    await f.move(260);
    // A second finger taps the Playlists tab of the dock.
    final tab = await tester.startGesture(
      tester.getCenter(bottomBarButton('Playlists')),
      pointer: 2,
    );
    await tab.up();
    await tester.pump();
    await tester.pump();
    await f.up();
    await tester.pumpAndSettle();
    expect(_top(router), isNot(_album));
    // Back on Library: the album is still there, shown, and Back leaves it.
    await tester.tap(bottomBarButton('Library'));
    await tester.pumpAndSettle();
    expect(_top(router), _album);
    expect(_ground, findsOneWidget);
    expect(tester.getTopLeft(_ground).dx, 0);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(_top(router), _songs);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  }, variant: _phones);

  testWidgets('Now Playing opened while the page is held: neither is lost', (
    tester,
  ) async {
    final (c, router) = await _open(
      tester,
      nowPlaying: const NowPlaying(entryId: 1, trackId: TrackId(9)),
    );
    await _push(tester, router, _album);
    final f = await TimedFinger.down(tester, 30);
    await f.move(260);
    c.read(nowPlayingPanelProvider.notifier).open();
    await _run(tester);
    await f.up();
    await _run(tester);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    c.read(nowPlayingPanelProvider.notifier).close();
    await _run(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(_top(router), _album);
    expect(tester.getTopLeft(_ground).dx, 0);
    expect(tester.takeException(), isNull);
    await _run(tester);
  }, variant: _phones);

  group('prompt editor (its exit guard answers through the router)', () {
    const editor = '/settings/ai/prompts/new';

    testWidgets('clean: leaves, never moving left, gesture closed', (
      tester,
    ) async {
      final (_, router) = await _open(tester);
      await _push(tester, router, editor);
      final navigator = Navigator.of(tester.element(_ground));
      final f = await TimedFinger.down(tester, 30);
      await f.move(260);
      await f.up();
      var last = tester.getTopLeft(_ground).dx;
      var elapsed = 0;
      for (var i = 0; i < 60 && _ground.evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        elapsed += 16;
        if (_ground.evaluate().isEmpty) break;
        final x = tester.getTopLeft(_ground).dx;
        expect(x, greaterThanOrEqualTo(last - 0.5), reason: 'moved left');
        last = x;
      }
      await tester.pumpAndSettle();
      expect(_ground, findsNothing);
      expect(_top(router), _songs);
      expect(navigator.userGestureInProgress, isFalse);
      // It leaves on the release settle, not on the shorter page-out.
      expect(elapsed, greaterThanOrEqualTo(300));
    }, variant: _phones);

    testWidgets('dirty: stays, nothing to swipe', (tester) async {
      final (_, router) = await _open(tester);
      await _push(tester, router, editor);
      await tester.enterText(find.byType(EditableText).first, 'Blinding');
      await tester.pump();
      await _quickSwipe(tester);
      expect(_ground, findsOneWidget);
      expect(tester.getTopLeft(_ground).dx, 0);
      expect(_top(router), editor);
      await tester.pump(const Duration(seconds: 2));
    }, variant: _phones);
  });

  group('help popover and the cutout strip (landscape)', () {
    Future<GoRouter> openSettingsPage(WidgetTester tester) async {
      const pad = FakeViewPadding(left: 59, right: 59);
      tester.view.padding = pad;
      tester.view.viewPadding = pad;
      addTearDown(tester.view.reset);
      final (_, router) = await _open(tester, width: 852, height: 393);
      await _push(tester, router, '/settings/library');
      return router;
    }

    Future<void> dragOnStrip(WidgetTester tester) async {
      final f = await TimedFinger.down(tester, 30, y: 200);
      await f.move(500, steps: 6, ms: 16);
      await f.up();
      await tester.pumpAndSettle();
    }

    testWidgets('a drag on the strip leaves the page', (tester) async {
      final router = await openSettingsPage(tester);
      await dragOnStrip(tester);
      expect(_ground, findsNothing);
      expect(_top(router), _songs);
    }, variant: _phones);

    testWidgets('with the popover open the page stays', (tester) async {
      final router = await openSettingsPage(tester);
      await tester.tap(find.byType(KHelpIcon).first);
      await tester.pumpAndSettle();
      await dragOnStrip(tester);
      expect(_ground, findsOneWidget);
      expect(_top(router), '/settings/library');
    }, variant: _phones);
  });
}
