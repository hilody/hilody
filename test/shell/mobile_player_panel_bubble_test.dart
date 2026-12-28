import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/small_player_providers.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/playback/ui/transport_buttons.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/shared_flight.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody/src/shell/ui/mobile_player_panel_layers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/cover_turn.dart';
import 'support/bubble_support.dart';
import 'support/now_playing_route_support.dart';
import 'support/panel_bubble_support.dart';
import 'support/player_panel_harness.dart'
    show panelState, pumpPlayerPanel, settlePanel;

void main() {
  testWidgets('Now Playing grows out of the pill and goes back into it, with '
      'one cover on every frame', (tester) async {
    await pumpRouteApp(tester);
    final pill = tester.getRect(pillBlock);
    final cover = pillBox(tester).deflate(4);

    await tapCover(tester);
    await tester.pump();
    expect(panelRect(tester), nearRect(pill));
    expect(tester.getRect(flightCover), nearRect(cover));
    expect(covers(), {'flight'});
    // Round from the start, as large as the ring it leaves.
    final disc = find.descendant(
      of: find.byType(StripPlay),
      matching: find.byType(KPlayButton),
    );
    expect(tester.getSize(disc).width, closeTo(40, 2));
    expect(tester.getSize(disc).aspectRatio, closeTo(1, 0.01));
    // The line of the card is not drawn over the pill's shape.
    expect(find.byKey(panelMiniProgressLineKey), findsNothing);

    await tester.pump(const Duration(milliseconds: 64));
    final value = panelState(tester).value;
    expect(value, inExclusiveRange(0.05, 0.9));
    // Widening with the way already made, not a thin column.
    expect(panelRect(tester)!.left, closeTo(pill.left * (1 - value), 1));
    // The title and Next, which the pill lacks, are not drawn beside it.
    expect(
      find.descendant(
        of: find.byType(PanelFlightClip),
        matching: find.byType(StripText),
      ),
      findsWidgets,
    );
    expect(flightRect(tester), panelRect(tester));
    expect(tester.getSize(disc).aspectRatio, closeTo(1, 0.01));
    await oneCover(tester, 40, 'opening');
    expect(panelRect(tester), const Rect.fromLTWH(0, 0, 400, 800));

    final finger = await tester.startGesture(const Offset(200, 120));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, 30));
      await oneCover(tester, 2, 'pulling $i');
    }
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, -30));
      await oneCover(tester, 2, 'pushing back $i');
    }
    await finger.up();
    await oneCover(tester, 40, 'let go');
    expect(panelState(tester).stage, 1);

    expect(await closeWithBack(tester), nearRect(pill));
    expect(covers(), {'pill'});
    expect(tester.getRect(pillBlock), pill);
    await unmountApp(tester);
  });

  testWidgets('a turned cover leaves the pill and comes back to it at its '
      'angle', (tester) async {
    await pumpRouteApp(tester);
    setCoverTurn(tester, bubblePlayer, 2);
    final flying = find.descendant(
      of: flightCover,
      matching: find.byType(TrackCover),
    );
    var seen = 0;
    Future<void> fly() async {
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (flying.evaluate().isEmpty) continue;
        final value = panelState(tester).value;
        expect(
          drawnTurn(tester, flying.first),
          moreOrLessEquals(
            2 * math.pow(math.max(0, 1 - value / 0.4), 2).toDouble(),
            epsilon: 0.02,
          ),
          reason: 'at $value',
        );
        seen++;
      }
    }

    await tapCover(tester);
    await fly();
    expect(panelState(tester).stage, 1);
    final opening = seen;
    expect(opening, greaterThan(5));
    await tester.binding.handlePopRoute();
    await fly();
    expect(seen, greaterThan(opening + 5));
    await tester.pumpAndSettle();
    expect(covers(), {'pill'});
    expect(
      drawnTurn(
        tester,
        find.descendant(of: bubblePlayer, matching: find.byType(TrackCover)),
      ),
      moreOrLessEquals(2),
    );
    await unmountApp(tester);
  });

  testWidgets('the queue opens straight from the pill and closes back into it, '
      'with one cover on every frame', (tester) async {
    final c = await pumpRouteApp(tester);
    final pill = tester.getRect(pillBlock);

    c.read(nowPlayingPanelProvider.notifier).openQueue();
    await tester.pump(const Duration(milliseconds: 16));
    expect(covers(), {'flight'});
    expect(flightRect(tester), panelRect(tester));
    await oneCover(tester, 80, 'opening the queue');
    expect(panelState(tester).value, 2);

    // Down to Now Playing, then into the pill.
    await tester.binding.handlePopRoute();
    await oneCover(tester, 80, 'closing the queue');
    expect(panelState(tester).value, 1);
    expect(await closeWithBack(tester), nearRect(pill));
    expect(covers(), {'pill'});
    expect(tester.getRect(pillBlock), pill);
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
      final pill = tester.getRect(pillBlock);
      expect(pill.left, KPillGeometry.sideMargin);
      expect(pill.top, lessThan(100));

      await tapCover(tester);
      await tester.pumpAndSettle();
      expect(panelState(tester).stage, 1);
      await tester.timedDragFrom(
        const Offset(200, 120),
        const Offset(0, 120 + kTouchSlop),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      expect(panelState(tester).stage, 0);
      expect(tester.getRect(pillBlock), pill);
      await unmountApp(tester);
    },
  );

  testWidgets('a tucked pill comes out before Now Playing opens, and counts '
      'its quiet time again after', (tester) async {
    final c = await pumpRouteApp(tester);
    final out = tester.getRect(pillBlock);
    c.read(bubbleHideAfterProvider.notifier).set(2);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(tester.getRect(pillBlock).right, greaterThan(400));

    c.read(nowPlayingPanelProvider.notifier).open();
    await tester.pump();
    await tester.pump();
    expect(panelRect(tester), nearRect(out));
    await tester.pumpAndSettle();
    expect(panelState(tester).stage, 1);

    expect(await closeWithBack(tester), nearRect(out));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(pillBlock), out);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.getRect(pillBlock).right, greaterThan(400));
    await unmountApp(tester);
  });

  testWidgets('a turned phone closes onto where the pill now stands', (
    tester,
  ) async {
    await pumpRouteApp(tester);
    await tapCover(tester);
    await tester.pumpAndSettle();

    tester.view.physicalSize =
        const Size(800, 400) * tester.view.devicePixelRatio;
    await tester.pumpAndSettle();
    final last = await closeWithBack(tester);
    final landed = tester.getRect(pillBlock);
    await tester.pumpAndSettle();

    expect(tester.getRect(pillBlock), landed);
    expect(last, nearRect(landed));
    await unmountApp(tester);
  });

  testWidgets('a Settings sub-page opens it from the pill; another page or the '
      'end of the song takes it down', (tester) async {
    var track = true;
    final c = await pumpRouteApp(tester, hasTrack: () => track);
    final router = c.read(routerProvider)..go('/settings/appearance');
    await tester.pumpAndSettle();
    final pill = tester.getRect(pillBlock);

    await tapCover(tester);
    await tester.pump();
    expect(panelRect(tester), nearRect(pill));
    await tester.pumpAndSettle();
    router.go('/settings');
    await tester.pumpAndSettle();
    expect(panelState(tester).stage, 0);
    expect(covers(), {'pill'});

    await tapCover(tester);
    await tester.pumpAndSettle();
    track = false;
    c.invalidate(hasCurrentTrackProvider);
    await tester.pumpAndSettle();
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(pillBlock, findsNothing);
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('a page over the panel gets the pill, and gives it back', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester);
    await tapCover(tester);
    await tester.pumpAndSettle();
    expect(drawn(pillBlock), isFalse);

    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    expect(drawn(pillBlock), isTrue);
    await systemBack(tester);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    expect(drawn(pillBlock), isFalse);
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
    await tapCover(tester);
    await oneCover(tester, 4, 'panel opening');
    expect(covers(), {'page'});
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(covers(), {'pill'});
    await tester.pumpAndSettle();

    // The page of its own, over the chat.
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tapCover(tester);
    await oneCover(tester, 4, 'route opening');
    expect(covers(), {'page'});
    await unmountApp(tester);
  });

  testWidgets('a changed style opens from what is there', (tester) async {
    final c = await pumpRouteApp(tester);
    c.read(smallPlayerProvider.notifier).set(SmallPlayer.card);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    expect(panelRect(tester)!.height, MiniPlayer.height);
    expect(find.byKey(panelMiniProgressLineKey), findsOneWidget);
    await tester.pumpAndSettle();
    await systemBack(tester);

    c.read(smallPlayerProvider.notifier).set(SmallPlayer.bubble);
    await tester.pumpAndSettle();
    final pill = tester.getRect(pillBlock);
    await tapCover(tester);
    await tester.pump();
    expect(panelRect(tester), nearRect(pill));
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
    expect(panelRect(tester), const Rect.fromLTWH(0, 873, 393, 0));
    await settlePanel(tester);
    expect(panelState(tester).stage, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the disc of Play comes in from the plain button of the pill', (
    tester,
  ) async {
    await pumpRouteApp(tester);
    double fill() => tester
        .widget<KPlayButton>(
          find.descendant(
            of: find.byType(StripPlay),
            matching: find.byType(KPlayButton),
          ),
        )
        .fill;
    await tapCover(tester);
    await tester.pump();
    expect(fill(), 0);
    final ring = find.descendant(
      of: find.byType(StripPlay),
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.foregroundPainter is KRingArcPainter,
      ),
    );
    expect(ring, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(fill(), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  for (final place in [1.0, 0.72]) {
    testWidgets('a Next the pill lacks comes in beside Play, never under it '
        '(pill at $place)', (tester) async {
      final c = await pumpRouteApp(tester);
      c.read(bubbleButtonsProvider.notifier).set(BubbleButtons.none);
      c
          .read(bubblePlaceProvider.notifier)
          .set(BubblePlace(BubbleSide.right, place));
      await tester.pumpAndSettle();
      final next = find.byType(StripNext);
      // How much of the flying Next shows.
      double shown() => tester
          .widget<KIconButtonColors>(
            find.descendant(of: next, matching: find.byType(KIconButtonColors)),
          )
          .rest!
          .a;
      Future<void> watch(double way) async {
        var last = way > 0 ? 0.0 : 1.0;
        final seen = <double>[];
        var frames = 0;
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          // Not there before the flight is, nor after it.
          if (next.evaluate().isEmpty) {
            if (frames > 0) break;
            continue;
          }
          frames++;
          final play = tester.getRect(find.byType(StripPlay));
          expect(
            tester.getRect(next).deflate(0.01).overlaps(play),
            isFalse,
            reason: 'way $way, frame $i',
          );
          final now = shown();
          expect((now - last) * way, greaterThanOrEqualTo(-0.001));
          last = now;
          seen.add(now);
        }
        expect(frames, greaterThan(3));
        // Comes in on the way, not whole at the pill's end.
        expect(way > 0 ? seen.first : seen.last, lessThan(0.5));
        expect(way > 0 ? seen.last : seen.first, greaterThan(0.5));
      }

      await tapCover(tester);
      await watch(1);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await watch(-1);
      await tester.pumpAndSettle();
      await unmountApp(tester);
    });
  }

  testWidgets('the Next of the pill flies from its place, never under Play', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester);
    c.read(bubbleButtonsProvider.notifier).set(BubbleButtons.next);
    await tester.pumpAndSettle();
    final own = tester.getRect(
      find.descendant(
        of: find.byType(KFloatingPill),
        matching: find.byType(NextButton),
      ),
    );
    final next = find.byType(StripNext);
    await tapCover(tester);
    Rect? first;
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (next.evaluate().isEmpty) {
        if (first != null) break;
        continue;
      }
      final rect = tester.getRect(next);
      first ??= rect;
      expect(
        rect.deflate(0.01).overlaps(tester.getRect(find.byType(StripPlay))),
        isFalse,
        reason: 'frame $i',
      );
    }
    expect((first!.center - own.center).distance, lessThan(8));
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  testWidgets('a floor lost while the panel was up is not where it closes to', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester);
    c.read(routerProvider).go('/settings/appearance');
    await tester.pumpAndSettle();
    final low = tester.getRect(pillBlock);
    // Something to stay above that is no route, and goes while nobody looks.
    final bar = OverlayEntry(
      builder: (_) => const Positioned(
        left: 0,
        right: 0,
        top: 600,
        height: 200,
        child: IgnorePointer(child: KFloatingFloor(child: SizedBox.expand())),
      ),
    );
    c
        .read(routerProvider)
        .routerDelegate
        .navigatorKey
        .currentState!
        .overlay!
        .insert(bar);
    await tester.pumpAndSettle();
    expect(tester.getRect(pillBlock).bottom, lessThan(600));
    await tapCover(tester);
    await tester.pumpAndSettle();
    bar.remove();
    await tester.pumpAndSettle();
    bar.dispose();

    expect(await closeWithBack(tester), nearRect(low));
    expect(tester.getRect(pillBlock), low);
    await unmountApp(tester);
  });

  testWidgets('a tucked pill is not where the panel first shows', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester);
    final out = tester.getRect(pillBlock);
    c.read(bubbleHideAfterProvider.notifier).set(2);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(tester.getRect(pillBlock).right, greaterThan(400));

    c.read(nowPlayingPanelProvider.notifier).open();
    var shown = 0;
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final rect = panelRect(tester);
      if (rect == null) continue;
      shown++;
      expect(rect.left, lessThanOrEqualTo(out.left + 1), reason: 'frame $i');
    }
    expect(shown, greaterThan(0));
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  testWidgets('a piece read outside the panel is moved to where it starts', (
    tester,
  ) async {
    final from = FlightSource();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            Positioned(
              left: 10,
              top: 20,
              width: 30,
              height: 30,
              child: SizedBox(key: from.key(FlightPiece.cover)),
            ),
          ],
        ),
      ),
    );
    final to = FlightSource();
    final cover = flightLayers(
      from,
      to,
      ancestor: () => null,
      fromOrigin: () => const Offset(4, 6),
    ).first;
    const moved = Rect.fromLTWH(6, 14, 30, 30);
    expect(cover.from(), moved);
    expect(cover.fromVisible!(), moved);
    from.dispose();
    to.dispose();
  });
}
