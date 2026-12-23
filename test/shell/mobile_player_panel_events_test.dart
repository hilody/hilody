import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/async_settle.dart';
import '../support/icon_button_finders.dart';
import 'support/player_panel_harness.dart';
import '../screens/now_playing/support/lyrics_block.dart';

void main() {
  for (final event in [
    'Back',
    'cancel',
    'resize',
    'empty',
    'next',
    'route',
    'theme',
  ]) {
    testWidgets('queue pull interrupted by $event', (tester) async {
      final brightness = ValueNotifier(Brightness.light);
      addTearDown(brightness.dispose);
      final host = await pumpPlayerPanel(tester, brightness: brightness);
      await openNowPlaying(tester);
      await tester.ensureVisible(byQueueCard());
      await tester.pump();
      await tester.tap(byQueueCard());
      await settlePanel(tester);
      await settleIo(tester);
      final panel = panelState(tester);
      final finger = await tester.startGesture(const Offset(3, 35));
      await finger.moveBy(const Offset(0, 60));
      await tester.pump();
      expect(panel.value, inExclusiveRange(1, 2));
      switch (event) {
        case 'Back':
          await tester.binding.handlePopRoute();
        case 'cancel':
          await finger.cancel();
        case 'resize':
          tester.view.physicalSize = const Size(450, 800);
        case 'empty':
          await host.run(tester, host.h.c.clearQueue);
        case 'next':
          await host.run(tester, host.h.c.next);
        case 'route':
          host.router!.go('/settings');
        case 'theme':
          brightness.value = Brightness.dark;
      }
      await tester.pump();
      await settleIo(tester);
      if (event != 'cancel') {
        await finger.moveBy(const Offset(0, 130));
        await finger.up();
      }
      await settlePanel(tester);
      expect(panel.value, switch (event) {
        'Back' || 'next' || 'theme' => 1,
        'empty' || 'route' => 0,
        _ => 2,
      });
    });
  }

  testWidgets(
    'one opening mounts MobileNowPlaying once and never builds QueuePanel; one closing unmounts it once',
    (tester) async {
      await pumpPlayerPanel(tester);
      expect(find.byType(MobileNowPlaying), findsNothing);
      expect(find.byType(QueuePanel), findsNothing);

      // Tap mini player to open: sample frames to verify it mounts once and
      // never flickers out during the settle.
      await tester.tap(find.byType(MiniPlayer));
      await tester.pump();
      State? npState;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byType(QueuePanel), findsNothing);
        if (find.byType(MobileNowPlaying).evaluate().isNotEmpty) {
          final s = tester.state(find.byType(MobileNowPlaying));
          npState ??= s;
          expect(s, same(npState));
        }
        if (panelState(tester).settled.value) break;
      }
      expect(npState, isNotNull);

      // Close: unmounts once on arrival at 0.
      collapsePlayer(tester);
      var unmounted = false;
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final present = find.byType(MobileNowPlaying).evaluate().isNotEmpty;
        if (unmounted) {
          expect(present, isFalse);
        } else if (!present) {
          unmounted = true;
        }
        if (panelState(tester).settled.value) break;
      }
      expect(unmounted, isTrue);
      expect(find.byType(MobileNowPlaying), findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
    },
  );

  testWidgets('song gone with finger halfway collapses the panel', (
    tester,
  ) async {
    final host = await pumpPlayerPanel(tester);
    final g = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    for (var i = 1; i <= 5; i++) {
      await g.moveBy(
        const Offset(0, -40),
        timeStamp: Duration(milliseconds: i * 50),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(panelState(tester).up, isTrue);

    await host.run(tester, host.h.c.clearQueue);
    await settleIo(tester);
    await settlePanel(tester);

    expect(panelState(tester).stage, 0);
    expect(panelState(tester).value, 0);
    expect(find.byType(MobileNowPlaying), findsNothing);

    await g.moveBy(const Offset(0, -100));
    await g.up();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 1));
    expect(panelState(tester).stage, 0);
  });

  testWidgets('moves after a resize/rotation do nothing', (tester) async {
    await pumpPlayerPanel(tester, size: const Size(393, 873));
    final g = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    for (var i = 1; i <= 4; i++) {
      await g.moveBy(
        const Offset(0, -30),
        timeStamp: Duration(milliseconds: i * 50),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(panelState(tester).up, isTrue);

    // Rotate window mid-drag.
    tester.view.physicalSize = const Size(873, 393);
    await tester.pump();
    await tester.pump();
    expect(panelState(tester).settled.value, isTrue);
    expect(panelState(tester).stage, 0);

    // Further moves on the old finger do nothing.
    await g.moveBy(const Offset(0, -150));
    await tester.pump();
    expect(panelState(tester).value, 0);
    await g.up();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets(
    'Back with one finger down then a second finger: only second moves',
    (tester) async {
      await pumpPlayerPanel(tester);
      await openNowPlaying(tester);

      // First finger pulls down from the cover.
      final first = await tester.startGesture(
        tester.getCenter(find.byType(NowPlayingCover)),
      );
      for (var i = 1; i <= 4; i++) {
        await first.moveBy(
          const Offset(0, 20),
          timeStamp: Duration(milliseconds: i * 50),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(panelState(tester).settled.value, isFalse);

      // Back starts closing to 0 and kills the first finger's drag.
      await tester.binding.handlePopRoute();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(panelState(tester).stage, 0);

      // First finger moves do nothing (its drag is dead).
      final vAfterBack = panelState(tester).value;
      await first.moveBy(const Offset(0, -100));
      await tester.pump();
      expect(panelState(tester).value, lessThanOrEqualTo(vAfterBack));

      // Second finger catches the moving panel and pulls it back up.
      final second = await tester.startGesture(
        const Offset(195, 500),
        pointer: 2,
      );
      for (var i = 1; i <= 6; i++) {
        await second.moveBy(
          const Offset(0, -25),
          timeStamp: Duration(milliseconds: i * 50),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(panelState(tester).value, greaterThan(vAfterBack));

      await first.up();
      await second.up(timeStamp: const Duration(milliseconds: 350));
      await settlePanel(tester);
      expect(panelState(tester).stage, 1);
    },
  );

  testWidgets(
    'pointer cancelled after a fast 150 dp move returns to stage before (card, cover, swiper, scrolled body)',
    (tester) async {
      await pumpPlayerPanel(tester, size: const Size(390, 844));

      // 1. Card drag up cancelled after fast 150 dp move -> returns to 0.
      final cardDrag = await tester.startGesture(
        tester.getCenter(find.byType(MiniPlayer)),
      );
      for (var i = 1; i <= 5; i++) {
        await cardDrag.moveBy(
          const Offset(0, -30),
          timeStamp: Duration(milliseconds: i * 10),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await cardDrag.cancel();
      await settlePanel(tester);
      expect(panelState(tester).stage, 0);
      expect(find.byType(MobileNowPlaying), findsNothing);

      // Open to stage 1.
      await openNowPlaying(tester);

      // 2. Cover drag down cancelled after fast 150 dp move -> returns to 1.
      final topDrag = await tester.startGesture(
        tester.getCenter(find.byType(NowPlayingCover)),
      );
      for (var i = 1; i <= 5; i++) {
        await topDrag.moveBy(
          const Offset(0, 30),
          timeStamp: Duration(milliseconds: i * 10),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await topDrag.cancel();
      await settlePanel(tester);
      expect(panelState(tester).stage, 1);

      // 3. Swiper drag down cancelled -> returns to 1.
      final bodyDrag = await tester.startGesture(
        tester.getCenter(find.byType(CoverSwiper)),
      );
      for (var i = 1; i <= 5; i++) {
        await bodyDrag.moveBy(
          const Offset(0, 30),
          timeStamp: Duration(milliseconds: i * 10),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await bodyDrag.cancel();
      await settlePanel(tester);
      expect(panelState(tester).stage, 1);

      // 4. Scrolled body drag down past top then cancelled -> returns to 1.
      final page = Scrollable.of(tester.element(find.byType(NowPlayingCover)))
          .position;
      page.jumpTo(page.maxScrollExtent);
      await tester.pump();
      final scrolledDrag = await tester.startGesture(
        tester.getCenter(find.byType(CoverSwiper)),
      );
      for (var i = 1; i <= 8; i++) {
        await scrolledDrag.moveBy(
          const Offset(0, 30),
          timeStamp: Duration(milliseconds: i * 10),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await scrolledDrag.cancel();
      await settlePanel(tester);
      expect(panelState(tester).stage, 1);
    },
  );

  testWidgets('393x873: pull on cover, title block and deck closes from top', (
    tester,
  ) async {
    await pumpPlayerPanel(tester, size: const Size(393, 873));

    for (final finder in [
      find.byType(CoverSwiper),
      find.text('T0'),
      find.byType(NowPlayingDeck),
    ]) {
      await openNowPlaying(tester);
      final g = await tester.startGesture(tester.getCenter(finder.first));
      for (var i = 1; i <= 6; i++) {
        await g.moveBy(
          Offset(0, (KPanelFeel.commitDistance + 20) / 6),
          timeStamp: Duration(milliseconds: i * 80),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up(timeStamp: const Duration(milliseconds: 520));
      await settlePanel(tester);
      expect(panelState(tester).stage, 0);
      expect(find.byType(MobileNowPlaying), findsNothing);
    }
  });

  testWidgets('from the pinned deck: a pull up at the end opens the queue, a '
      'pull down halfway closes', (tester) async {
    await pumpPlayerPanel(tester, size: const Size(360, 500));
    await openNowPlaying(tester);
    final page = Scrollable.of(tester.element(find.byType(NowPlayingCover)))
        .position;
    expect(page.maxScrollExtent, greaterThan(0));

    page.jumpTo(page.maxScrollExtent);
    await tester.pump();
    await tester.drag(find.byType(NowPlayingDeck), const Offset(0, -150));
    await settlePanel(tester);
    expect(panelState(tester).stage, 2);
    await tester.binding.handlePopRoute();
    await settlePanel(tester);
    expect(panelState(tester).stage, 1);

    // Outside the scroll view, the deck pulls the panel whatever the offset.
    page.jumpTo(page.maxScrollExtent / 2);
    await tester.pump();
    final g = await tester.startGesture(
      tester.getCenter(find.byType(NowPlayingDeck)),
    );
    for (var i = 1; i <= 6; i++) {
      await g.moveBy(
        Offset(0, (KPanelFeel.commitDistance + 20) / 6),
        timeStamp: Duration(milliseconds: i * 80),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up(timeStamp: const Duration(milliseconds: 520));
    await settlePanel(tester);
    expect(panelState(tester).stage, 0);
  });

  testWidgets('a pull up on the deck opens the queue; a sideways drag turns '
      'its page and leaves the panel', (tester) async {
    await pumpPlayerPanel(tester, size: const Size(393, 873));
    await openNowPlaying(tester);
    final deck = find.byType(NowPlayingDeck);
    String shown() => tester.widget<KBottomDeck>(find.byType(KBottomDeck)).page;
    expect(shown(), 'next');

    await tester.drag(deck, const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(shown(), 'info');
    expect(panelState(tester).value, 1);

    await tester.drag(deck, const Offset(0, -200));
    await settlePanel(tester);
    expect(panelState(tester).stage, 2);
    await tester.binding.handlePopRoute();
    await settlePanel(tester);
    // The vertical pull turned nothing.
    expect(shown(), 'info');
  });

  testWidgets('on a page not at its end, a pull up on the deck does nothing; '
      'a tap still opens the queue', (tester) async {
    await pumpPlayerPanel(tester, size: const Size(360, 500));
    await openNowPlaying(tester);
    final page = Scrollable.of(tester.element(find.byType(NowPlayingCover)))
        .position;
    expect(page.maxScrollExtent, greaterThan(0));
    await tester.drag(find.byType(NowPlayingDeck), const Offset(0, -200));
    await settlePanel(tester);
    expect(panelState(tester).value, 1);
    expect(page.pixels, 0);
    await showNextPage(tester);
    await tester.tap(byQueueCard());
    await settlePanel(tester);
    expect(panelState(tester).stage, 2);
  });

  testWidgets(
    'scrolled halfway, one drag down past top closes; next opening starts at top; swipe up at end opens the queue',
    (tester) async {
      await pumpPlayerPanel(tester, size: const Size(360, 470));
      await openNowPlaying(tester);

      final page = Scrollable.of(tester.element(find.byType(NowPlayingCover)))
          .position;
      expect(page.maxScrollExtent, greaterThan(0));

      // A fresh swipe at the end opens the queue.
      page.jumpTo(page.maxScrollExtent);
      await tester.pump();
      await tester.dragFrom(const Offset(180, 300), const Offset(0, -150));
      await settlePanel(tester);
      expect(panelState(tester).stage, 2);
      await tester.binding.handlePopRoute();
      await settlePanel(tester);
      expect(panelState(tester).stage, 1);

      // Scrolled halfway: one drag down past top by commitDistance + 10 closes.
      final half = page.maxScrollExtent / 2;
      page.jumpTo(half);
      await tester.pump();
      final total = half + KPanelFeel.commitDistance + 10;
      final g = await tester.startGesture(
        tester.getCenter(find.byType(CoverSwiper)),
      );
      for (var i = 1; i <= 6; i++) {
        await g.moveBy(
          Offset(0, total / 6),
          timeStamp: Duration(milliseconds: i * 80),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up(timeStamp: const Duration(milliseconds: 520));
      await settlePanel(tester);
      expect(panelState(tester).stage, 0);

      // Reopen: starts at scroll offset 0.
      await openNowPlaying(tester);
      final newPage = Scrollable.of(
        tester.element(find.byType(NowPlayingCover)),
      ).position;
      expect(newPage.pixels, 0);
    },
  );

  testWidgets('tap at the card Play place at value 0.02 does nothing', (
    tester,
  ) async {
    final host = await pumpPlayerPanel(tester);
    final playCenter = tester.getCenter(byAnyIconButton('Pause'));
    expect(host.container.read(isPlayingProvider), isTrue);

    // Drag up slightly so panel is at ~0.02 and unsettled (drag layer covers it).
    final g = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    await g.moveBy(const Offset(0, -15));
    await tester.pump();
    expect(panelState(tester).value, greaterThan(0));
    expect(panelState(tester).settled.value, isFalse);

    // Tap at Play's coordinates while panel is moving: absorbed by drag layer.
    await tester.tapAt(playCenter);
    await tester.pump();
    expect(host.container.read(isPlayingProvider), isTrue);

    await g.up();
    await settlePanel(tester);
  });

  testWidgets(
    'catching the moving panel on seek band, cover, or status bar moves the panel without seeking or skipping',
    (tester) async {
      final host = await pumpPlayerPanel(tester);
      await openNowPlaying(tester);
      final initialEntry = host.container
          .read(nowPlayingProvider)
          .value
          ?.entryId;
      final seekCenter = tester.getCenter(find.byType(NowPlayingSeekSlot));
      final coverCenter = tester.getCenter(find.byType(CoverSwiper));

      // Start closing by the collapse action, wait until halfway down, then catch on the
      // cover and drag up past commitDistance.
      collapsePlayer(tester);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(panelState(tester).settled.value, isFalse);

      final catchCover = await tester.startGesture(
        Offset(coverCenter.dx, coverCenter.dy + 256),
      );
      for (var i = 1; i <= 6; i++) {
        await catchCover.moveBy(
          const Offset(0, -25),
          timeStamp: Duration(milliseconds: i * 50),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await catchCover.up(timeStamp: const Duration(milliseconds: 350));
      await settlePanel(tester);
      expect(panelState(tester).stage, 1);
      expect(
        host.container.read(nowPlayingProvider).value?.entryId,
        initialEntry,
      );

      // Start closing again, catch on seek band and drag up -> returns to 1.
      collapsePlayer(tester);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final catchSeek = await tester.startGesture(seekCenter);
      for (var i = 1; i <= 6; i++) {
        await catchSeek.moveBy(
          const Offset(0, -25),
          timeStamp: Duration(milliseconds: i * 50),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await catchSeek.up(timeStamp: const Duration(milliseconds: 350));
      await settlePanel(tester);
      expect(panelState(tester).stage, 1);

      // Start closing again, catch on the panel's status-bar strip and drag up -> returns to 1.
      tester.view.padding = const FakeViewPadding(top: 44);
      addTearDown(tester.view.resetPadding);
      await tester.pump();
      collapsePlayer(tester);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final vCatch = panelState(tester).value;
      expect(vCatch, lessThan(1));
      expect(vCatch, greaterThan(0.1));
      final panelRectTop =
          (1 - vCatch) *
          tester.getRect(find.byType(MiniPlayer, skipOffstage: false)).top;
      final catchStatus = await tester.startGesture(
        Offset(195, panelRectTop + 12),
      );
      for (var i = 1; i <= 6; i++) {
        await catchStatus.moveBy(
          const Offset(0, -25),
          timeStamp: Duration(milliseconds: i * 50),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(panelState(tester).value, greaterThan(vCatch));
      await catchStatus.up(timeStamp: const Duration(milliseconds: 350));
      await settlePanel(tester);
      expect(panelState(tester).stage, 1);
    },
  );

  testWidgets('song change during a drag keeps the finger active', (
    tester,
  ) async {
    final host = await pumpPlayerPanel(tester);
    final g = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    await g.moveBy(
      const Offset(0, -40),
      timeStamp: const Duration(milliseconds: 40),
    );
    await tester.pump(const Duration(milliseconds: 16));
    final vBefore = panelState(tester).value;
    expect(vBefore, greaterThan(0));

    // Skip to next song mid-drag.
    await host.run(tester, host.h.c.next);
    await settleIo(tester);

    // Same finger continues moving the panel past commitDistance.
    for (var i = 1; i <= 4; i++) {
      await g.moveBy(
        const Offset(0, -30),
        timeStamp: Duration(milliseconds: 40 + i * 50),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(panelState(tester).value, greaterThan(vBefore));
    await g.up(timeStamp: const Duration(milliseconds: 300));
    await settlePanel(tester);
    expect(panelState(tester).stage, 1);
  });

  testWidgets(
    'scrolled 40 dp: hard downward fling stays open, drag past top by commitDistance + 1 closes; at top: short fast fling closes',
    (tester) async {
      await pumpPlayerPanel(tester, size: const Size(360, 470));
      await openNowPlaying(tester);

      ScrollPosition pagePos() =>
          Scrollable.of(tester.element(find.byType(NowPlayingCover))).position;

      // Ensure the page can scroll at least 40 dp.
      expect(pagePos().maxScrollExtent, greaterThanOrEqualTo(40));

      // 1. Scrolled 40 dp, hard downward fling that passes top by ~40 dp (< commitDistance):
      // release uses distance only -> stays at Now Playing (value 1).
      pagePos().jumpTo(40);
      await tester.pump();
      final hardFling = await tester.startGesture(
        tester.getCenter(find.byType(CoverSwiper)),
      );
      for (var i = 1; i <= 4; i++) {
        await hardFling.moveBy(
          const Offset(0, 20),
          timeStamp: Duration(milliseconds: i * 8),
        );
        await tester.pump(const Duration(milliseconds: 8));
      }
      await hardFling.up(timeStamp: const Duration(milliseconds: 36));
      await settlePanel(tester);
      expect(panelState(tester).stage, 1);
      expect(panelState(tester).value, 1);
      expect(pagePos().pixels, 0);

      // 2. Scrolled 40 dp, drag down past top by commitDistance + 1 -> closes.
      pagePos().jumpTo(40);
      await tester.pump();
      final totalDown = 40 + KPanelFeel.commitDistance + 1;
      final pastCommit = await tester.startGesture(
        tester.getCenter(find.byType(CoverSwiper)),
      );
      for (var i = 1; i <= 6; i++) {
        await pastCommit.moveBy(
          Offset(0, totalDown / 6),
          timeStamp: Duration(milliseconds: i * 80),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await pastCommit.up(timeStamp: const Duration(milliseconds: 520));
      await settlePanel(tester);
      expect(panelState(tester).stage, 0);
      expect(find.byType(MobileNowPlaying), findsNothing);

      // 3. At top, short fast fling (< commitDistance, > commitFling) -> closes.
      await openNowPlaying(tester);
      expect(pagePos().pixels, 0);
      final shortFling = await tester.startGesture(
        tester.getCenter(find.byType(CoverSwiper)),
      );
      for (var i = 1; i <= 3; i++) {
        await shortFling.moveBy(
          const Offset(0, 15),
          timeStamp: Duration(milliseconds: i * 8),
        );
        await tester.pump(const Duration(milliseconds: 8));
      }
      await shortFling.up(timeStamp: const Duration(milliseconds: 28));
      await settlePanel(tester);
      expect(panelState(tester).stage, 0);
      expect(find.byType(MobileNowPlaying), findsNothing);
    },
  );

  testWidgets(
    'card gone mid-drag (navigating to Settings) cancels the drag, settles back, and later drags work',
    (tester) async {
      final host = await pumpPlayerPanel(tester);
      final g = await tester.startGesture(
        tester.getCenter(find.byType(MiniPlayer)),
      );
      for (var i = 1; i <= 5; i++) {
        await g.moveBy(
          const Offset(0, -40),
          timeStamp: Duration(milliseconds: i * 50),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(panelState(tester).up, isTrue);
      expect(panelState(tester).value, greaterThan(0));

      // Navigate to Settings: mini player card unmounts mid-drag.
      host.router!.go('/settings');
      await tester.pump();
      await settlePanel(tester);

      expect(panelState(tester).stage, 0);
      expect(panelState(tester).value, 0);
      expect(panelState(tester).settled.value, isTrue);
      expect(find.byType(MobileNowPlaying), findsNothing);

      await g.moveBy(const Offset(0, -80));
      await g.up();
      await tester.pump();

      // Return to shell: mini player is back and a later drag opens the panel.
      host.router!.go('/shell');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(MiniPlayer), findsOneWidget);

      final g2 = await tester.startGesture(
        tester.getCenter(find.byType(MiniPlayer)),
      );
      for (var i = 1; i <= 6; i++) {
        await g2.moveBy(
          Offset(0, -(KPanelFeel.commitDistance + 20) / 6),
          timeStamp: Duration(milliseconds: i * 80),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g2.up(timeStamp: const Duration(milliseconds: 520));
      await settlePanel(tester);
      expect(panelState(tester).stage, 1);
      expect(find.byType(MobileNowPlaying), findsOneWidget);
    },
  );

  testWidgets('theme change mid-drag keeps the finger active', (tester) async {
    final brightness = ValueNotifier(Brightness.light);
    addTearDown(brightness.dispose);
    await pumpPlayerPanel(tester, brightness: brightness);

    final g = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    await g.moveBy(
      const Offset(0, -40),
      timeStamp: const Duration(milliseconds: 40),
    );
    await tester.pump(const Duration(milliseconds: 16));
    final vBefore = panelState(tester).value;
    expect(vBefore, greaterThan(0));

    // Flip theme mid-drag.
    brightness.value = Brightness.dark;
    await tester.pump();

    // Same finger keeps driving the panel past commitDistance.
    for (var i = 1; i <= 5; i++) {
      await g.moveBy(
        const Offset(0, -30),
        timeStamp: Duration(milliseconds: 40 + i * 50),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(panelState(tester).value, greaterThan(vBefore));
    await g.up(timeStamp: const Duration(milliseconds: 350));
    await settlePanel(tester);
    expect(panelState(tester).stage, 1);
  });

  testWidgets('route pushed mid-drag cancels cleanly and later drags work', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    final g = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    for (var i = 1; i <= 4; i++) {
      await g.moveBy(
        const Offset(0, -40),
        timeStamp: Duration(milliseconds: i * 50),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(panelState(tester).up, isTrue);

    // Push a full-screen route over the shell mid-drag.
    final nav = Navigator.of(
      tester.element(find.byType(MiniPlayer)),
      rootNavigator: true,
    );
    nav.push<void>(
      MaterialPageRoute(
        builder: (_) => const Scaffold(body: Center(child: Text('Pushed'))),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(panelState(tester).stage, 0);
    expect(panelState(tester).value, 0);
    expect(panelState(tester).settled.value, isTrue);

    // Old finger moves do nothing.
    await g.moveBy(const Offset(0, -100));
    await g.up();
    await tester.pump();
    expect(panelState(tester).value, 0);

    // Pop route and confirm a later drag works.
    nav.pop();
    await tester.pumpAndSettle();

    final g2 = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    for (var i = 1; i <= 6; i++) {
      await g2.moveBy(
        Offset(0, -(KPanelFeel.commitDistance + 20) / 6),
        timeStamp: Duration(milliseconds: i * 80),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g2.up(timeStamp: const Duration(milliseconds: 520));
    await settlePanel(tester);
    expect(panelState(tester).stage, 1);
  });
}
