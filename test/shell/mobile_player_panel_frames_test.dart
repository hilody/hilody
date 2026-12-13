import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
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

        // At value ~0.01 the flying title sits near the card's vertical band.
        final titleRect = tester.getRect(find.byType(StripText).first);
        expect(titleRect.top, greaterThanOrEqualTo(cardRect.top - 25));
        expect(titleRect.bottom, lessThanOrEqualTo(cardRect.bottom + 25));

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
    '30 drag moves with playback paused cause 0 rebuilds, 0 layouts and 0 repaints of the page behind and Now Playing body',
    (tester) async {
      final pageBehindCounts = RenderCounts();
      final host = await pumpPlayerPanel(
        tester,
        shellBody: RepaintBoundary(
          child: RenderCounter(
            counts: pageBehindCounts,
            child: const Center(child: Text('Static shell page')),
          ),
        ),
      );
      // Pause playback so the seek timer does not tick during the measurement.
      await host.run(tester, host.h.c.playPause);
      await settleIo(tester);

      // Start an upward drag so the panel is already mounted and up.
      final g = await tester.startGesture(
        tester.getCenter(find.byType(MiniPlayer)),
      );
      await g.moveBy(const Offset(0, -25));
      await tester.pump();
      await tester.pump();
      expect(find.byType(MobileNowPlaying), findsOneWidget);

      // Reset counters and hook rebuild observer after mount.
      pageBehindCounts.reset();
      var behindRebuilds = 0;
      var npRebuilds = 0;
      final previousCallback = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (Element e, bool builtOnce) {
        if (e.widget is Text &&
            (e.widget as Text).data == 'Static shell page') {
          behindRebuilds++;
        }
        if (e.widget is MobileNowPlaying || e.widget is NowPlayingScrollPage) {
          npRebuilds++;
        }
        previousCallback?.call(e, builtOnce);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previousCallback);

      for (var i = 0; i < 30; i++) {
        await g.moveBy(const Offset(0, -8));
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(behindRebuilds, 0);
      expect(pageBehindCounts.layouts, 0);
      expect(pageBehindCounts.paints, 0);
      expect(npRebuilds, 0);

      await g.up();
      await settlePanel(tester);
    },
  );
}
