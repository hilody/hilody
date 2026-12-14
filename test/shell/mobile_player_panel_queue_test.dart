import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/now_playing_button_row.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/now_playing_header.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/cover_swiper.dart';

import '../playback/support/controller_harness.dart' show ctx;

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/ui/queue/queue_row.dart';
import 'package:kanaru/src/screens/now_playing/ui/queue_panel.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/queue_stage.dart';

import '../support/async_settle.dart';
import '../support/icon_button_finders.dart';
import 'support/player_panel_harness.dart';

Future<void> openQueue(WidgetTester tester) async {
  await tester.ensureVisible(byQueueTile());
  await tester.pump();
  await tester.tap(byQueueTile());
  await settlePanel(tester);
  await settleIo(tester);
  expect(panelState(tester).value, 2);
  expect(find.byType(QueuePanel), findsOneWidget);
}

Future<void> startHoldFlight(WidgetTester tester) async {
  await pumpPlayerPanel(tester);
  final panel = panelState(tester);
  await tester.longPress(find.byType(MiniPlayer));
  for (var i = 0; i < 20 && panel.value < 1.2; i++) {
    await tester.pump(const Duration(milliseconds: 8));
  }
  expect(panel.value, inExclusiveRange(1, 1.6));
}

void main() {
  const frame = Duration(milliseconds: 16);

  testWidgets('holding builds the page then the queue before motion', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    final panel = panelState(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    await tester.pump(kLongPressTimeout);
    expect(find.byType(MobileNowPlaying, skipOffstage: false), findsOneWidget);
    expect(find.byType(QueueStage, skipOffstage: false), findsNothing);
    expect(panel.value, 0);
    await tester.pump(frame);
    expect(find.byType(QueueStage), findsOneWidget);
    expect(panel.value, 0);
    for (var i = 0; i < 3 && panel.value == 0; i++) {
      await tester.pump(frame);
    }
    expect(panel.value, greaterThan(0));
    await finger.up();
    await settlePanel(tester);
  });

  Future<void> tapTile(WidgetTester tester) async {
    await pumpPlayerPanel(tester);
    await openNowPlaying(tester);
    await tester.ensureVisible(byQueueTile());
    await tester.pump();
    await tester.tap(byQueueTile());
  }

  testWidgets('the tile starts the queue spring after the mount frame', (
    tester,
  ) async {
    await tapTile(tester);
    final panel = panelState(tester);
    await tester.pump();
    expect(find.byType(QueueStage), findsOneWidget);
    expect(panel.value, 1);
    await tester.pump(frame);
    expect(panel.value, 1);
    await tester.pump(frame);
    expect(panel.value, greaterThan(1));
    await settlePanel(tester);
  });

  for (final back in [true, false]) {
    testWidgets(
      '${back ? "Back" : "A drag"} cancels the pending queue spring',
      (tester) async {
        await tapTile(tester);
        final panel = panelState(tester);
        expect(panel.stage, 2);
        if (back) {
          expect(panel.handleBack(), isTrue);
        } else {
          final drag = panel.startDrag();
          expect(drag.alive, isTrue);
          drag.end(-1000);
        }
        await tester.pump();
        for (var i = 0; i < 2; i++) {
          await tester.pump(const Duration(seconds: 1));
          expect(panel.value, 1);
          expect(panel.stage, 1);
          expect(panel.settled.value, isTrue);
        }
      },
    );
  }

  testWidgets('reduced motion mounts the queue on the hold frame', (
    tester,
  ) async {
    await pumpPlayerPanel(tester, reduceMotion: true);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    await tester.pump(kLongPressTimeout);
    expect(panelState(tester).value, 2);
    expect(panelState(tester).settled.value, isTrue);
    expect(find.byType(QueueStage), findsOneWidget);
    await finger.up();
  });

  testWidgets('restoring the open queue mounts it on the first frame', (
    tester,
  ) async {
    final host = await pumpPlayerPanel(tester);
    host.router!.go('/');
    await tester.pumpAndSettle();
    expect(find.byType(MiniPlayer, skipOffstage: false), findsNothing);
    host.container.read(nowPlayingPanelProvider.notifier).openQueue();
    host.router!.go('/shell');
    await tester.pump();
    expect(panelState(tester).value, 2);
    expect(panelState(tester).settled.value, isTrue);
    expect(find.byType(QueueStage, skipOffstage: false), findsOneWidget);
    await settleIo(tester);
  });

  for (final stage in [1, 2]) {
    testWidgets('a short pull at stage $stage skips page and row rebuilds', (
      tester,
    ) async {
      await pumpPlayerPanel(tester);
      await openNowPlaying(tester);
      if (stage == 2) {
        await openQueue(tester);
        expect(find.byType(QueueRow), findsWidgets);
      }
      final panel = panelState(tester);
      final previous = debugOnRebuildDirtyWidget;
      var pages = 0;
      var rows = 0;
      var stages = 0;
      try {
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          if (element.widget is MobileNowPlaying) pages++;
          if (element.widget is QueueRow) rows++;
          if (element.widget is QueueStage) stages++;
          previous?.call(element, builtOnce);
        };
        final finger = await tester.startGesture(const Offset(3, 3));
        await finger.moveBy(const Offset(0, 20));
        await tester.pump();
        expect(panel.settled.value, isFalse);
        await finger.up();
        await settlePanel(tester);
        expect(panel.settled.value, isTrue);
        expect(panel.value, stage);
        expect([pages, rows, stages], [0, 0, 0]);
      } finally {
        debugOnRebuildDirtyWidget = previous;
      }
    });
  }

  for (final entry in ['rest', 'hold', 'tile', 'swipe']) {
    testWidgets(
      'hard header fling and recatch stop at Now Playing from $entry',
      (tester) async {
        await pumpPlayerPanel(tester);
        final panel = panelState(tester);
        if (entry == 'hold') {
          await tester.longPress(find.byType(MiniPlayer));
          await settlePanel(tester);
        } else {
          await openNowPlaying(tester);
          if (entry == 'rest') {
            await openQueue(tester);
          } else if (entry == 'tile') {
            await tester.ensureVisible(byQueueTile());
            await tester.pump();
            await tester.tap(byQueueTile());
          } else {
            await tester.drag(find.byType(CoverSwiper), const Offset(0, -180));
          }
        }
        await tester.pump();
        if (entry == 'tile' || entry == 'swipe') {
          for (var i = 0; i < 25 && panel.value < 1.94; i++) {
            await tester.pump(const Duration(milliseconds: 8));
          }
          expect(panel.settled.value, isFalse);
        }
        expect(panel.stage, 2);
        Future<void> fling(Offset header) async {
          final finger = await tester.startGesture(header);
          for (var i = 1; i <= 10; i++) {
            await finger.moveBy(
              const Offset(0, 67),
              timeStamp: Duration(milliseconds: i * 15),
            );
            await tester.pump(const Duration(milliseconds: 15));
          }
          await finger.up(timeStamp: const Duration(milliseconds: 150));
          expect(panel.stage, 1);
        }

        await fling(tester.getCenter(find.text('Queue').last));
        // Catch the closing sheet before Now Playing is exposed. A second
        // downward fling must not carry this transition past its destination.
        await tester.pump();
        expect(panel.value, inExclusiveRange(1, 2));
        await fling(const Offset(190, 160));
        await settlePanel(tester);
        expect(panel.value, 1);
      },
    );
  }

  testWidgets(
    'a full pull from the strip keeps the queue mounted until release',
    (tester) async {
      await pumpPlayerPanel(tester);
      await openNowPlaying(tester);
      await openQueue(tester);
      final panel = panelState(tester);
      final queue = tester.element(find.byType(QueueStage));
      final finger = await tester.startGesture(const Offset(3, 3));
      for (var i = 0; i < 43; i++) {
        await finger.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 40));
        expect(queue.mounted, isTrue);
      }
      expect(panel.value, 1);
      expect(panel.settled.value, isFalse);
      await finger.up();
      await settlePanel(tester);
      expect(panel.value, 1);
      expect(queue.mounted, isFalse);
    },
  );

  testWidgets("holding the mini player travels through one without settling", (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    final panel = panelState(tester);
    expect(panel.value, 0);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(panel.stage, 2);
    await finger.up();
    var previous = 0.0;
    var sawMiniTravel = false;
    var sawQueueTravel = false;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final value = panel.value;
      expect(value, greaterThanOrEqualTo(previous));
      previous = value;
      if (panel.settled.value) break;
      if (value > 0 && value < 1) sawMiniTravel = true;
      if (value > 1 && value < 2) sawQueueTravel = true;
      if (value <= 1) {
        final fade = find.ancestor(
          of: find.byType(NowPlayingButtonRow),
          matching: find.byType(KPanelFade),
        );
        expect(
          KPanelFade.opacityOfRenderObject(tester.renderObject(fade)),
          lessThan(1),
        );
      }
      // The shared pieces head straight to the strip, never via the large page cover.
      final cover = tester.widget<StripCover>(find.byType(StripCover));
      expect(
        cover.rect.width,
        lessThanOrEqualTo(KQueueStripGeometry.coverSize),
        reason: 'panel value $value',
      );
      for (final type in [StripText, StripPlay, StripNext]) {
        expect(find.byType(type), findsOneWidget);
      }
    }
    expect(sawMiniTravel && sawQueueTravel, isTrue);
    expect(panel.settled.value, isTrue);
    expect(panel.value, 2);
    await tester.binding.handlePopRoute();
    await settlePanel(tester);
    expect(panel.value, 1);
  });

  testWidgets('Back interrupts the hold flight and opens Now Playing', (
    tester,
  ) async {
    await startHoldFlight(tester);
    await tester.binding.handlePopRoute();
    await settlePanel(tester);
    expect(panelState(tester).value, 1);
  });

  testWidgets('a drag cannot catch the hold flight until the queue settles', (
    tester,
  ) async {
    await startHoldFlight(tester);
    final panel = panelState(tester);

    final finger = await tester.startGesture(const Offset(190, 160));
    for (var i = 0; i < 3; i++) {
      final before = panel.value;
      await finger.moveBy(const Offset(0, 60));
      await tester.pump(const Duration(milliseconds: 16));
      expect(panel.value, greaterThan(before));
      expect(panel.stage, 2);
      final cover = tester.widget<StripCover>(find.byType(StripCover));
      expect(
        cover.rect.width,
        lessThanOrEqualTo(KQueueStripGeometry.coverSize),
      );
    }
    await finger.up();
    await settlePanel(tester);
    expect(panel.settled.value, isTrue);
    expect(panel.value, 2);

    await tester.drag(find.text('Queue').last, const Offset(0, 180));
    await settlePanel(tester);
    expect(panel.value, 1);
  });

  testWidgets(
    "catching the opening page before the end cannot open the queue",
    (tester) async {
      await pumpPlayerPanel(tester, size: const Size(390, 844));
      await tester.tap(find.byType(MiniPlayer));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      expect(panelState(tester).value, lessThan(1));
      await tester.dragFrom(const Offset(190, 600), const Offset(0, -220));
      await settlePanel(tester);
      expect(panelState(tester).value, 1);
    },
  );
  for (final flick in [true, false]) {
    testWidgets(
      'opening with flick=$flick never mounts the queue and closing unmounts it once',
      (tester) async {
        await pumpPlayerPanel(tester);
        final card = find.byType(MiniPlayer);
        if (flick) {
          await tester.fling(card, const Offset(0, -130), 1000);
        } else {
          await tester.tap(card);
        }
        final queue = find.byType(QueuePanel, skipOffstage: false);
        for (var i = 0; i < 45; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(queue, findsNothing);
        }
        expect(panelState(tester).value, 1);
        await openQueue(tester);
        final element = tester.element(queue);
        await tester.binding.handlePopRoute();
        for (var i = 0; i < 45; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (element.mounted) {
            expect(tester.element(queue), same(element));
          } else {
            expect(queue, findsNothing);
          }
        }
        expect(element.mounted, isFalse);
      },
    );
  }
  for (final size in [const Size(393, 873), const Size(360, 640)]) {
    testWidgets(
      'header scrolls before a fresh upward swipe opens the queue at $size',
      (tester) async {
        await pumpPlayerPanel(tester, size: size);
        tester.view.padding = FakeViewPadding(top: 24, bottom: 24);
        addTearDown(tester.view.resetPadding);
        await tester.pump();
        await openNowPlaying(tester);
        final header = find.byType(NowPlayingHeader);
        final page = Scrollable.of(tester.element(header)).position;
        expect(page.maxScrollExtent, greaterThan(0));
        await tester.drag(header, Offset(0, -page.maxScrollExtent - 160));
        await settlePanel(tester);
        expect(panelState(tester).value, 1);
        expect(page.pixels, page.maxScrollExtent);
        final offset = page.pixels;
        await tester.dragFrom(const Offset(180, 360), const Offset(0, -170));
        await settlePanel(tester);
        expect(panelState(tester).value, 2);
        await tester.binding.handlePopRoute();
        await settlePanel(tester);
        expect(page.pixels, offset);
      },
    );
  }
  testWidgets('after Hide the page fits and one swipe opens the queue', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    await openNowPlaying(tester);
    await tester.tap(find.text('Hide'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      Scrollable.of(tester.element(find.byType(NowPlayingHeader)))
          .position
          .maxScrollExtent,
      0,
    );
    await tester.drag(find.byType(CoverSwiper), const Offset(0, -160));
    await settlePanel(tester);
    expect(panelState(tester).value, 2);
  });
  for (final count in [1, 5, 200]) {
    testWidgets('pull the first row of $count songs to return to the page', (
      tester,
    ) async {
      final host = await pumpPlayerPanel(tester);
      await host.run(
        tester,
        () => host.h.c.playTracks(
          List.generate(count, (i) => host.h.tracks[i % host.h.tracks.length]),
          context: ctx,
        ),
      );
      await openNowPlaying(tester);
      await openQueue(tester);
      final row = find.byType(QueueRow).first;
      final position = Scrollable.of(tester.element(row)).position;
      final panel = panelState(tester);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      final up = await tester.startGesture(const Offset(190, 225));
      for (var i = 0; i < 4; i++) {
        await up.moveBy(const Offset(0, -30));
        await tester.pump();
        expect(panel.settled.value, isTrue);
        expect(panel.value, 2);
      }
      await up.up();
      position.jumpTo(0);
      await tester.pump();
      if (count == 200) {
        position.jumpTo(600);
        await tester.pump();
        final down = await tester.startGesture(const Offset(190, 300));
        for (var i = 0; i < 5; i++) {
          await down.moveBy(const Offset(0, 40));
          await tester.pump(const Duration(milliseconds: 60));
          expect(panel.settled.value, isTrue);
          expect(panel.value, 2);
        }
        expect(position.pixels, inExclusiveRange(0, 600));
        await down.up();
        await tester.flingFrom(
          const Offset(190, 300),
          const Offset(0, 150),
          4000,
        );
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(panel.value, 2);
          expect(panel.settled.value, isTrue);
        }
        expect(position.pixels, 0);

        await tester.drag(row, const Offset(0, -200));
        await settlePanel(tester);
        expect(position.pixels, greaterThan(0));
        expect(panelState(tester).value, 2);
      }
      await tester.dragFrom(
        const Offset(190, 270),
        Offset(0, position.pixels + 160),
      );
      await settlePanel(tester);
      expect(panelState(tester).value, 1);
    });
  }

  testWidgets(
    'Queue tile opens the list and Back descends one step at a time',
    (tester) async {
      await pumpPlayerPanel(tester);
      await openNowPlaying(tester);
      await openQueue(tester);
      for (final target in [1, 0]) {
        await tester.binding.handlePopRoute();
        await settlePanel(tester);
        expect(panelState(tester).value, target);
      }
    },
  );
  testWidgets('pulling the first row down returns to Now Playing', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    await openNowPlaying(tester);
    await openQueue(tester);
    await tester.drag(find.byType(QueueRow).first, const Offset(0, 160));
    await settlePanel(tester);
    expect(panelState(tester).value, 1);
  });
}
