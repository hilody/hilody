import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/small_player_providers.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody/src/shell/ui/mobile_player_panel_layers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'support/bubble_support.dart';
import 'support/now_playing_route_support.dart';
import 'support/player_panel_harness.dart'
    show panelState, pumpPlayerPanel, settlePanel;

final _flight = find.byType(StripCover);

final _pageCover = find.descendant(
  of: find.descendant(
    of: find.byType(MobileNowPlaying),
    matching: find.byWidgetPredicate(
      (w) => w is FlightPieceHost && w.piece == FlightPiece.cover,
    ),
  ),
  matching: find.byType(KeyedSubtree),
);

final _pillBlock = find.descendant(
  of: bubblePlayer,
  matching: find.byType(KFloatingBlock),
);

/// Whether any of [finder] is painted.
bool _drawn(Finder finder) => finder.evaluate().any((e) {
  var drawn = true;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Opacity && w.opacity == 0) drawn = false;
    if (w is FadeTransition && w.opacity.value == 0) drawn = false;
    return drawn;
  });
  return drawn;
});

Set<String> _covers() => {
  if (_drawn(_flight)) 'flight',
  if (_drawn(_pageCover)) 'page',
  if (_drawn(_pillBlock)) 'pill',
};

/// Exactly one cover on each of [frames] frames.
Future<void> _oneCover(WidgetTester tester, int frames, String when) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(_covers(), hasLength(1), reason: '$when, frame $i');
  }
}

/// The panel as it is cut now; null while it is down.
Rect? _panelRect(WidgetTester tester) {
  final layer = find.byType(PanelSurfaceLayer);
  if (layer.evaluate().isEmpty) return null;
  final clip = find
      .descendant(of: layer, matching: find.byType(ClipRRect))
      .first;
  final box = tester.renderObject<RenderBox>(clip);
  return tester
      .widget<ClipRRect>(clip)
      .clipper!
      .getClip(box.size)
      .outerRect
      .shift(box.localToGlobal(Offset.zero));
}

/// Closes with Back and returns where the panel was on its last frame.
Future<Rect> _close(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  var last = Rect.zero;
  for (var i = 0; i < 80; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(_covers(), hasLength(1), reason: 'closing, frame $i');
    final rect = _panelRect(tester);
    if (rect == null) break;
    last = rect;
  }
  expect(_panelRect(tester), isNull);
  return last;
}

/// The settle stops within a dp of its end.
Matcher _near(Rect rect) => rectMoreOrLessEquals(rect, epsilon: 3);

Future<void> _tapCover(WidgetTester tester) =>
    tester.tapAt(pillBox(tester).center);

void main() {
  testWidgets('Now Playing grows out of the pill and goes back into it, with '
      'one cover on every frame', (tester) async {
    await pumpRouteApp(tester);
    final pill = tester.getRect(_pillBlock);
    final cover = pillBox(tester).deflate(4);

    await _tapCover(tester);
    await tester.pump();
    expect(_panelRect(tester), _near(pill));
    expect(tester.getRect(_flight), _near(cover));
    expect(_covers(), {'flight'});
    // The line of the card is not drawn over the pill's shape.
    expect(find.byKey(panelMiniProgressLineKey), findsNothing);

    await tester.pump(const Duration(milliseconds: 64));
    final value = panelState(tester).value;
    expect(value, inExclusiveRange(0.05, 0.9));
    // Widening with the way already made, not a thin column.
    expect(_panelRect(tester)!.left, closeTo(pill.left * (1 - value), 1));
    await _oneCover(tester, 40, 'opening');
    expect(_panelRect(tester), const Rect.fromLTWH(0, 0, 400, 800));

    final finger = await tester.startGesture(const Offset(200, 120));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, 30));
      await _oneCover(tester, 2, 'pulling $i');
    }
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, -30));
      await _oneCover(tester, 2, 'pushing back $i');
    }
    await finger.up();
    await _oneCover(tester, 40, 'let go');
    expect(panelState(tester).stage, 1);

    expect(await _close(tester), _near(pill));
    expect(_covers(), {'pill'});
    expect(tester.getRect(_pillBlock), pill);
    await unmountApp(tester);
  });

  testWidgets(
    'from a pill at the top, on the left, a slow pull of 120 closes',
    (tester) async {
      final c = await pumpRouteApp(tester);
      c
          .read(bubblePlaceProvider.notifier)
          .set(const BubblePlace(BubbleSide.left, 0));
      await tester.pumpAndSettle();
      final pill = tester.getRect(_pillBlock);
      expect(pill.left, KPillGeometry.sideMargin);
      expect(pill.top, lessThan(100));

      await _tapCover(tester);
      await tester.pumpAndSettle();
      expect(panelState(tester).stage, 1);
      await tester.timedDragFrom(
        const Offset(200, 120),
        const Offset(0, 120 + kTouchSlop),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      expect(panelState(tester).stage, 0);
      expect(tester.getRect(_pillBlock), pill);
      await unmountApp(tester);
    },
  );

  testWidgets('a tucked pill comes out before Now Playing opens, and counts '
      'its quiet time again after', (tester) async {
    final c = await pumpRouteApp(tester);
    final out = tester.getRect(_pillBlock);
    c.read(bubbleHideAfterProvider.notifier).set(2);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(tester.getRect(_pillBlock).right, greaterThan(400));

    c.read(nowPlayingPanelProvider.notifier).open();
    await tester.pump();
    await tester.pump();
    expect(_panelRect(tester), _near(out));
    await tester.pumpAndSettle();
    expect(panelState(tester).stage, 1);

    expect(await _close(tester), _near(out));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(_pillBlock), out);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.getRect(_pillBlock).right, greaterThan(400));
    await unmountApp(tester);
  });

  testWidgets('a turned phone closes onto where the pill now stands', (
    tester,
  ) async {
    await pumpRouteApp(tester);
    await _tapCover(tester);
    await tester.pumpAndSettle();

    tester.view.physicalSize =
        const Size(800, 400) * tester.view.devicePixelRatio;
    await tester.pumpAndSettle();
    final last = await _close(tester);
    final landed = tester.getRect(_pillBlock);
    await tester.pumpAndSettle();

    expect(tester.getRect(_pillBlock), landed);
    expect(last, _near(landed));
    await unmountApp(tester);
  });

  testWidgets('a Settings sub-page opens it from the pill; another page or the '
      'end of the song takes it down', (tester) async {
    var track = true;
    final c = await pumpRouteApp(tester, hasTrack: () => track);
    final router = c.read(routerProvider)..go('/settings/appearance');
    await tester.pumpAndSettle();
    final pill = tester.getRect(_pillBlock);

    await _tapCover(tester);
    await tester.pump();
    expect(_panelRect(tester), _near(pill));
    await tester.pumpAndSettle();
    router.go('/settings');
    await tester.pumpAndSettle();
    expect(panelState(tester).stage, 0);
    expect(_covers(), {'pill'});

    await _tapCover(tester);
    await tester.pumpAndSettle();
    track = false;
    c.invalidate(hasCurrentTrackProvider);
    await tester.pumpAndSettle();
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(_pillBlock, findsNothing);
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('a page over the panel gets the pill, and gives it back', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester);
    await _tapCover(tester);
    await tester.pumpAndSettle();
    expect(_drawn(_pillBlock), isFalse);

    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    expect(_drawn(_pillBlock), isTrue);
    await systemBack(tester);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    expect(_drawn(_pillBlock), isFalse);
    await unmountApp(tester);
  });

  testWidgets('with reduced motion the pill is never drawn over Now Playing', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final c = await pumpRouteApp(tester);

    // The panel.
    await _tapCover(tester);
    await _oneCover(tester, 4, 'panel opening');
    expect(_covers(), {'page'});
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(_covers(), {'pill'});
    await tester.pumpAndSettle();

    // The page of its own, over the chat.
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await _tapCover(tester);
    await _oneCover(tester, 4, 'route opening');
    expect(_covers(), {'page'});
    await unmountApp(tester);
  });

  testWidgets('a changed style opens from what is there', (tester) async {
    final c = await pumpRouteApp(tester);
    c.read(smallPlayerProvider.notifier).set(SmallPlayer.card);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    expect(_panelRect(tester)!.height, MiniPlayer.height);
    expect(find.byKey(panelMiniProgressLineKey), findsOneWidget);
    await tester.pumpAndSettle();
    await systemBack(tester);

    c.read(smallPlayerProvider.notifier).set(SmallPlayer.bubble);
    await tester.pumpAndSettle();
    final pill = tester.getRect(_pillBlock);
    await _tapCover(tester);
    await tester.pump();
    expect(_panelRect(tester), _near(pill));
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  testWidgets('with no pill to measure the panel still opens from the bottom', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    final c = ProviderScope.containerOf(
      tester.element(find.byType(MiniPlayer)),
    );
    // Nothing lays a pill over this harness.
    c.read(smallPlayerProvider.notifier).set(SmallPlayer.bubble);
    await tester.pumpAndSettle();
    c.read(nowPlayingPanelProvider.notifier).open();
    await tester.pump();
    expect(_panelRect(tester), const Rect.fromLTWH(0, 873, 393, 0));
    await settlePanel(tester);
    expect(panelState(tester).stage, 1);
    expect(tester.takeException(), isNull);
  });
}
