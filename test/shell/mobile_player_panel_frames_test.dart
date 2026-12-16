import 'package:flutter/rendering.dart' show debugOnProfilePaint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/playback/ui/transport_buttons.dart';
import 'package:hilody/src/screens/now_playing/ui/favorite_button.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_button_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/async_settle.dart';
import '../support/render_counter.dart';
import 'support/player_panel_harness.dart';

void main() {
  for (final reduceMotion in [false, true]) {
    testWidgets(
      'at 0.01 the flight paints title, Play and Next at the card places and the dock hides (reduceMotion: $reduceMotion)',
      (tester) async {
        await pumpPlayerPanel(tester, reduceMotion: reduceMotion);
        final cardRect = tester.getRect(find.byType(MiniPlayer));
        final cardTitleRect = tester.getRect(
          find.descendant(
            of: find.byType(MiniPlayer),
            matching: find.text('T0'),
          ),
        );
        final cardPlayRect = tester.getRect(
          find.descendant(
            of: find.byType(MiniPlayer),
            matching: find.byType(PlayPauseButton),
          ),
        );
        final cardNextRect = tester.getRect(
          find.descendant(
            of: find.byType(MiniPlayer),
            matching: find.byType(NextButton),
          ),
        );

        final g = await tester.startGesture(cardRect.center);
        await g.moveBy(const Offset(0, -10));
        await tester.pump();
        expect(panelState(tester).value, greaterThan(0));
        expect(panelState(tester).value, lessThan(0.1));

        // The dock's mini player card is hidden (opacity 0).
        final cardOpacity = tester.widget<Opacity>(
          find
              .descendant(
                of: find.byType(MiniPlayer),
                matching: find.byType(Opacity),
              )
              .first,
        );
        expect(cardOpacity.opacity, 0);

        // The flight paints cover, text, Play and Next inside the panel.
        expect(find.byType(StripCover), findsWidgets);
        expect(find.byType(StripText), findsWidgets);
        expect(find.byType(StripPlay), findsWidgets);
        expect(find.byType(StripNext), findsWidgets);

        // At value ~0.01 title, Play and Next sit at the card's places.
        final titleRect = tester.getRect(find.byType(StripText).first);
        final playRect = tester.getRect(find.byType(StripPlay).first);
        final nextRect = tester.getRect(find.byType(StripNext).first);
        expect(titleRect.left, closeTo(cardTitleRect.left, 25));
        expect(titleRect.center.dy, closeTo(cardTitleRect.center.dy, 25));
        expect(playRect.center.dx, closeTo(cardPlayRect.center.dx, 25));
        expect(playRect.center.dy, closeTo(cardPlayRect.center.dy, 25));
        expect(nextRect.center.dx, closeTo(cardNextRect.center.dx, 25));
        expect(nextRect.center.dy, closeTo(cardNextRect.center.dy, 25));

        await g.up();
        await settlePanel(tester);
      },
    );
  }

  testWidgets(
    '360x640 at 200% text: no overflow at rest or during drag even with cover scrolled out',
    (tester) async {
      await pumpPlayerPanel(tester, size: const Size(360, 640), textScale: 2.0);
      await openNowPlaying(tester);

      final page = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(NowPlayingScrollPage),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      page.jumpTo(page.maxScrollExtent);
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Drag through multiple values from 1 down toward 0.
      final g = await tester.startGesture(const Offset(180, 120));
      for (final dy in [10.0, 40.0, 120.0, 120.0, 120.0]) {
        await g.moveBy(
          Offset(0, dy),
          timeStamp: const Duration(milliseconds: 50),
        );
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
      }
      await g.up();
      await settlePanel(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'full-range drag including v 0.75..1 causes 0 rebuilds, 0 layouts and 0 repaints of the real page behind and Now Playing body',
    (tester) async {
      final pageBehindCounts = RenderCounts();
      final npBodyCounts = RenderCounts();
      var behindRebuilds = 0;

      MobileNowPlaying.debugBodyWrapper = (child) =>
          RenderCounter(counts: npBodyCounts, child: child);
      addTearDown(() => MobileNowPlaying.debugBodyWrapper = null);

      final host = await pumpPlayerPanel(
        tester,
        // No extra RepaintBoundary or const Text: relies on MobileShell's own
        // production RepaintBoundary around the page behind.
        shellBody: RenderCounter(
          counts: pageBehindCounts,
          child: Builder(
            builder: (_) {
              behindRebuilds++;
              return ListView.builder(
                itemCount: 20,
                itemExtent: 64,
                itemBuilder: (_, i) => Text('Library row $i'),
              );
            },
          ),
        ),
      );
      // Pause playback so the seek timer does not tick during the measurement.
      await host.run(tester, host.h.c.playPause);
      await settleIo(tester);

      // Open and settle so every KPanelFade RepaintBoundary has populated its
      // cached layer once, then drag down across 1 -> 0.05 and back up to 0.98
      // so we cross v 0.75..1 in both directions with 0 faded-child repaints.
      await openNowPlaying(tester);
      expect(find.byType(MobileNowPlaying), findsOneWidget);

      // Capture real render objects inside Now Playing's fading slots to verify
      // even the faded children don't repaint when crossing v 0.75..1.
      final fadedChildren = <RenderObject>{
        tester.renderObject(find.byType(FavoriteButton)),
        tester.renderObject(find.byType(NowPlayingButtonRow)),
        tester.renderObject(find.byType(NowPlayingSeekSlot)),
      };

      // Start a downward drag from the top of the page so the panel is active
      // and settled -> false has already rebuilt once before we start measuring.
      final travel = tester.getSize(find.byType(MobileNowPlaying)).height;
      final g = await tester.startGesture(const Offset(180, 120));
      await g.moveBy(const Offset(0, 25));
      await tester.pump();
      await g.moveBy(const Offset(0, 10));
      await tester.pump();
      expect(panelState(tester).settled.value, isFalse);
      expect(panelState(tester).value, lessThan(1.0));

      // Reset counters and hook rebuild + paint observers after mount.
      behindRebuilds = 0;
      pageBehindCounts.reset();
      npBodyCounts.reset();
      var npRebuilds = 0;
      final rebuiltWidgets = <String>[];
      var fadedChildPaints = 0;

      final previousRebuild = debugOnRebuildDirtyWidget;
      final previousPaint = debugOnProfilePaint;
      try {
        debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
          if (e.widget is MobileNowPlaying ||
              e.findAncestorWidgetOfExactType<MobileNowPlaying>() != null) {
            npRebuilds++;
            rebuiltWidgets.add(e.widget.runtimeType.toString());
          }
          previousRebuild?.call(e, builtOnce);
        };
        debugOnProfilePaint = (RenderObject ro) {
          if (fadedChildren.contains(ro)) fadedChildPaints++;
          previousPaint?.call(ro);
        };

        // Drag down across 0.95 -> 0.05 (20 moves), then back up to ~0.98
        // (20 moves), crossing 0.75..1 in both directions.
        final step = (travel * 0.85) / 20;
        var sawFadeWindowDown = false;
        for (var i = 0; i < 20; i++) {
          await g.moveBy(Offset(0, step));
          await tester.pump(const Duration(milliseconds: 16));
          final v = panelState(tester).value;
          if (v >= KPanelFeel.tilesFadeInStart && v < 1.0) {
            sawFadeWindowDown = true;
          }
        }
        expect(sawFadeWindowDown, isTrue);
        expect(panelState(tester).value, lessThan(0.2));

        var sawFadeWindowUp = false;
        for (var i = 0; i < 20; i++) {
          await g.moveBy(Offset(0, -step));
          await tester.pump(const Duration(milliseconds: 16));
          final v = panelState(tester).value;
          if (v >= KPanelFeel.tilesFadeInStart && v < 1.0) {
            sawFadeWindowUp = true;
          }
        }
        expect(sawFadeWindowUp, isTrue);
        expect(panelState(tester).value, greaterThan(0.9));
      } finally {
        debugOnRebuildDirtyWidget = previousRebuild;
        debugOnProfilePaint = previousPaint;
      }

      expect(behindRebuilds, 0);
      expect(pageBehindCounts.layouts, 0);
      expect(pageBehindCounts.paints, 0);
      expect(npRebuilds, 0, reason: 'rebuilt: $rebuiltWidgets');
      expect(npBodyCounts.layouts, 0);
      expect(npBodyCounts.paints, 0);
      expect(fadedChildPaints, 0);

      await g.up();
      await settlePanel(tester);
    },
  );
}
