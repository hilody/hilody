import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/state/lyrics_hidden_provider.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/mini_player_vertical.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_header.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/icon_button_finders.dart';
import 'support/player_panel_harness.dart';

void main() {
  void expectLibraryOffstage() {
    expect(find.text('Library row 0'), findsNothing);
    expect(find.text('Library row 0', skipOffstage: false), findsOneWidget);
  }

  testWidgets('the library stays offstage while the queue opens', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    await openNowPlaying(tester);
    final panel = panelState(tester)..goTo(2);
    for (var i = 0; i < 30 && panel.value <= 1.2; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(panel.value, inExclusiveRange(1.2, 1.8));
    expectLibraryOffstage();
    await settlePanel(tester);
  });

  testWidgets('dragging Now Playing reveals the library below one', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    await openNowPlaying(tester);
    final panel = panelState(tester);
    final drag = panel.startDrag();
    await tester.pump();
    expect(panel.settled.value, isFalse);
    expectLibraryOffstage();
    drag.update(-240);
    await tester.pump();
    expect(panel.value, inExclusiveRange(0, .8));
    expect(find.text('Library row 0'), findsOneWidget);
    drag.end(0);
    await settlePanel(tester);
  });

  testWidgets('collapsing the queue keeps the library offstage above one', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    final panel = panelState(tester)..goTo(2, animate: false);
    await tester.pump();
    panel.goTo(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(panel.value, inExclusiveRange(1, 2));
    expectLibraryOffstage();
    await settlePanel(tester);
  });

  testWidgets('the hold flight continues above one with the library offstage', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    final panel = panelState(tester);
    await tester.longPress(find.byType(MiniPlayer));
    for (var i = 0; i < 20 && panel.value < 1.2; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(panel.value, inExclusiveRange(1, 1.6));
    expect(find.byType(StripCover), findsOneWidget);
    expectLibraryOffstage();
    await settlePanel(tester);
  });

  testWidgets('tap opens to 1 and chevron closes to 0', (tester) async {
    await pumpPlayerPanel(tester);
    expect(panelState(tester).stage, 0);
    expect(find.byType(MobileNowPlaying), findsNothing);

    await openNowPlaying(tester);
    expect(panelState(tester).stage, 1);
    expect(panelState(tester).value, 1);
    expect(find.byType(MobileNowPlaying), findsOneWidget);

    await tester.tap(byIconButton('Minimise'));
    await tester.pump();
    await settlePanel(tester);
    expect(panelState(tester).stage, 0);
    expect(panelState(tester).value, 0);
    expect(find.byType(MobileNowPlaying), findsNothing);
  });

  testWidgets('card swipe up past commitDistance opens, short of it returns', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    final center = tester.getCenter(find.byType(MiniPlayer));

    // Short of commitDistance: returns to 0.
    final short = await tester.startGesture(center);
    for (var i = 1; i <= 5; i++) {
      await short.moveBy(
        Offset(0, -(KPanelFeel.commitDistance - 1) / 5),
        timeStamp: Duration(milliseconds: i * 100),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await short.up(timeStamp: const Duration(milliseconds: 550));
    await settlePanel(tester);
    expect(panelState(tester).stage, 0);
    expect(find.byType(MobileNowPlaying), findsNothing);

    // Past commitDistance: opens to 1.
    final long = await tester.startGesture(center);
    for (var i = 1; i <= 6; i++) {
      await long.moveBy(
        Offset(0, -(KPanelFeel.commitDistance + 10) / 6),
        timeStamp: Duration(milliseconds: i * 100),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await long.up(timeStamp: const Duration(milliseconds: 650));
    await settlePanel(tester);
    expect(panelState(tester).stage, 1);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
  });

  testWidgets('fast upward flick after 20 dp opens', (tester) async {
    await pumpPlayerPanel(tester);
    final center = tester.getCenter(find.byType(MiniPlayer));

    final g = await tester.startGesture(center);
    await g.moveBy(
      const Offset(0, -10),
      timeStamp: const Duration(milliseconds: 10),
    );
    await g.moveBy(
      const Offset(0, -10),
      timeStamp: const Duration(milliseconds: 20),
    );
    await g.moveBy(
      const Offset(0, -10),
      timeStamp: const Duration(milliseconds: 30),
    );
    await g.up(timeStamp: const Duration(milliseconds: 35));
    await settlePanel(tester);

    expect(panelState(tester).stage, 1);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
  });

  testWidgets(
    'landing dip never exceeds landingDip and returns to 0 after tap and hard flick',
    (tester) async {
      await pumpPlayerPanel(tester);
      await openNowPlaying(tester);

      // Tap chevron to close and sample card vertical offset per frame.
      await tester.tap(byIconButton('Minimise'));
      var maxDipTap = 0.0;
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final vState = tester.state<MiniPlayerVerticalState>(
          find.byType(MiniPlayerVertical, skipOffstage: false),
        );
        if (vState.offset > maxDipTap) maxDipTap = vState.offset;
        expect(vState.offset, lessThanOrEqualTo(KPanelFeel.landingDip + 0.5));
      }
      expect(maxDipTap, greaterThan(0));
      expect(
        tester
            .state<MiniPlayerVerticalState>(find.byType(MiniPlayerVertical))
            .offset,
        closeTo(0, 0.2),
      );

      // Reopen and close with a hard downward flick.
      await openNowPlaying(tester);
      final headerCenter = tester.getCenter(find.byType(NowPlayingHeader));
      final g = await tester.startGesture(headerCenter);
      for (var i = 1; i <= 5; i++) {
        await g.moveBy(
          const Offset(0, 40),
          timeStamp: Duration(milliseconds: i * 10),
        );
      }
      await g.up(timeStamp: const Duration(milliseconds: 55));

      var maxDipFlick = 0.0;
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final vState = tester.state<MiniPlayerVerticalState>(
          find.byType(MiniPlayerVertical, skipOffstage: false),
        );
        if (vState.offset > maxDipFlick) maxDipFlick = vState.offset;
        expect(vState.offset, lessThanOrEqualTo(KPanelFeel.landingDip + 0.5));
      }
      expect(maxDipFlick, greaterThan(0));
      expect(
        tester
            .state<MiniPlayerVerticalState>(find.byType(MiniPlayerVertical))
            .offset,
        closeTo(0, 0.2),
      );
    },
  );

  testWidgets(
    'tap opening does not re-enter goTo from its own provider write',
    (tester) async {
      final host = await pumpPlayerPanel(tester);
      var transitions = 0;
      panelState(tester).settled.addListener(() {
        if (!panelState(tester).settled.value) transitions++;
      });

      await openNowPlaying(tester);
      expect(host.container.read(nowPlayingPanelProvider).open, isTrue);
      expect(transitions, 1);
    },
  );

  testWidgets(
    'hidden lyric block stays frozen while panel moves and updates when settled',
    (tester) async {
      final host = await pumpPlayerPanel(tester);
      await openNowPlaying(tester);

      // Hide the lyric block.
      host.container
          .read(lyricsHiddenProvider.notifier)
          .hide(host.container.read(playingLyricsProvider));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<NowPlayingScrollPage>(find.byType(NowPlayingScrollPage))
            .lineHidden,
        isTrue,
      );

      // Start dragging down halfway (panel becomes unsettled).
      final g = await tester.startGesture(
        tester.getCenter(find.byType(NowPlayingHeader)),
      );
      for (var i = 0; i < 4; i++) {
        await g.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(panelState(tester).settled.value, isFalse);

      // Clear hidden (simulating Next track arriving) while mid-drag.
      host.container.read(lyricsHiddenProvider.notifier).show();
      await tester.pump();
      expect(
        tester
            .widget<NowPlayingScrollPage>(find.byType(NowPlayingScrollPage))
            .lineHidden,
        isTrue,
      );

      // Release short of commitDistance so panel settles back at 1.
      await g.up();
      await settlePanel(tester);
      expect(
        tester
            .widget<NowPlayingScrollPage>(find.byType(NowPlayingScrollPage))
            .lineHidden,
        isFalse,
      );
    },
  );

  testWidgets(
    'hidden lyric block stays frozen during an opening drag from the mini player',
    (tester) async {
      final host = await pumpPlayerPanel(tester);
      host.container
          .read(lyricsHiddenProvider.notifier)
          .hide(host.container.read(playingLyricsProvider));
      await tester.pump();

      final g = await tester.startGesture(
        tester.getCenter(find.byType(MiniPlayer)),
      );
      for (var i = 1; i <= 6; i++) {
        await g.moveBy(
          const Offset(0, -25),
          timeStamp: Duration(milliseconds: i * 100),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(NowPlayingScrollPage), findsOneWidget);
      expect(
        tester
            .widget<NowPlayingScrollPage>(find.byType(NowPlayingScrollPage))
            .lineHidden,
        isTrue,
      );

      // Clear hidden mid-opening: stays frozen until settled.
      host.container.read(lyricsHiddenProvider.notifier).show();
      await tester.pump();
      expect(
        tester
            .widget<NowPlayingScrollPage>(find.byType(NowPlayingScrollPage))
            .lineHidden,
        isTrue,
      );

      await g.up(timeStamp: const Duration(milliseconds: 650));
      await settlePanel(tester);
      expect(
        tester
            .widget<NowPlayingScrollPage>(find.byType(NowPlayingScrollPage))
            .lineHidden,
        isFalse,
      );
    },
  );

  testWidgets(
    'iOS status-bar tap scrolls Now Playing to top and leaves library offset unchanged',
    (tester) async {
      tester.view.padding = const FakeViewPadding(top: 44);
      addTearDown(tester.view.resetPadding);
      final libraryScroll = ScrollController();
      addTearDown(libraryScroll.dispose);
      await pumpPlayerPanel(
        tester,
        size: const Size(390, 844),
        libraryScroll: libraryScroll,
      );
      libraryScroll.jumpTo(300);
      await tester.pump();
      expect(libraryScroll.offset, 300);

      await openNowPlaying(tester);
      final npScrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(NowPlayingScrollPage),
          matching: find.byType(Scrollable),
        ),
      );
      npScrollable.position.jumpTo(npScrollable.position.maxScrollExtent);
      await tester.pump();
      expect(npScrollable.position.pixels, greaterThan(0));

      // Send the real iOS status-bar scroll-to-top signal: Now Playing's
      // Scaffold must scroll to top while the covered library list stays at 300.
      tester.simulateStatusBarTap();
      await tester.pumpAndSettle();

      expect(npScrollable.position.pixels, 0);
      expect(libraryScroll.offset, 300);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );
}
