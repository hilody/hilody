import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/state/browse/selection_providers.dart';
import 'package:kanaru/src/library/ui/selection/selection_bar.dart';
import 'package:kanaru/src/library/ui/selection/selection_panel.dart';
import 'package:kanaru/src/playback/state/mini_player_flight.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/playback/ui/transport_buttons.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/now_playing_header.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/queue_sheet.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../support/async_settle.dart';
import '../support/icon_button_finders.dart';
import 'support/player_panel_harness.dart';

List<int> _trackExit(WidgetTester tester) {
  final exits = <int>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemNavigator.pop') exits.add(exits.length);
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return exits;
}

void main() {
  testWidgets('Back at stage 1 closes to 0', (tester) async {
    final exits = _trackExit(tester);
    await pumpPlayerPanel(tester);
    await openNowPlaying(tester);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await settlePanel(tester);

    expect(panelState(tester).stage, 0);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(exits, isEmpty);
  });

  testWidgets(
    'Back with a finger down closes to 0 and later moves do nothing',
    (tester) async {
      await pumpPlayerPanel(tester);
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

      await tester.binding.handlePopRoute();
      await tester.pump();
      await settlePanel(tester);
      expect(panelState(tester).stage, 0);
      expect(panelState(tester).value, 0);

      // Later moves from the same dead finger do nothing.
      await g.moveBy(const Offset(0, -150));
      await tester.pump(const Duration(milliseconds: 16));
      await g.up();
      await settlePanel(tester);
      expect(panelState(tester).stage, 0);
      expect(panelState(tester).value, 0);
    },
  );

  testWidgets(
    'Back 50 ms after a release towards 1 closes to 0 and app stays',
    (tester) async {
      final exits = _trackExit(tester);
      await pumpPlayerPanel(tester);

      // Release a drag past commitDistance so the panel starts settling towards 1.
      final g = await tester.startGesture(
        tester.getCenter(find.byType(MiniPlayer)),
      );
      for (var i = 1; i <= 6; i++) {
        await g.moveBy(
          Offset(0, -(KPanelFeel.commitDistance + 20) / 6),
          timeStamp: Duration(milliseconds: i * 80),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up(timeStamp: const Duration(milliseconds: 520));
      await tester.pump(const Duration(milliseconds: 50));
      expect(panelState(tester).stage, 1);
      expect(panelState(tester).settled.value, isFalse);

      await tester.binding.handlePopRoute();
      await tester.pump();
      await settlePanel(tester);

      expect(panelState(tester).stage, 0);
      expect(panelState(tester).value, 0);
      expect(find.byType(MobileNowPlaying), findsNothing);
      expect(exits, isEmpty);
    },
  );

  testWidgets(
    'closing the panel removes an open lyrics route without animation',
    (tester) async {
      await pumpPlayerPanel(tester);
      await openNowPlaying(tester);

      tester
          .widget<MobileNowPlaying>(find.byType(MobileNowPlaying))
          .onOpenLyrics!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LyricsScreen), findsOneWidget);

      panelState(tester).goTo(0);
      await tester.pump();
      expect(find.byType(LyricsScreen), findsNothing);
      await settlePanel(tester);
      expect(panelState(tester).stage, 0);
    },
  );

  testWidgets(
    'queue route open above: Back twice in 100 ms leaves originals shown once',
    (tester) async {
      final host = await pumpPlayerPanel(tester);
      await openNowPlaying(tester);

      await tester.ensureVisible(byQueueTile());
      await tester.pump();
      await tester.tap(byQueueTile());
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await settleIo(tester);
      expect(find.byType(QueueSheetPage), findsOneWidget);

      // First Back pops the queue route; 100 ms later second Back closes the
      // panel and removes the animating queue route immediately.
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.binding.handlePopRoute();
      await tester.pump();
      await settlePanel(tester);
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(QueueSheetPage), findsNothing);
      expect(find.byType(MobileNowPlaying), findsNothing);
      expect(panelState(tester).stage, 0);
      expect(
        host.container.read(miniPlayerFlightProvider).hidden.value,
        isFalse,
      );
      expect(find.byType(NowPlayingHeader), findsNothing);
    },
  );

  testWidgets(
    'Back order: queue selection panel -> queue route -> repeat menu -> panel -> page below stays',
    (tester) async {
      final host = await pumpPlayerPanel(tester);
      await openNowPlaying(tester);

      // Open repeat menu on Now Playing, then Back closes only the menu.
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(RepeatButton)),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNWidgets(5));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNothing);
      expect(panelState(tester).stage, 1);

      // Open queue sheet and expand selection panel inside it.
      await tester.ensureVisible(byQueueTile());
      await tester.pump();
      await tester.tap(byQueueTile());
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await settleIo(tester);
      expect(find.byType(QueueSheetPage), findsOneWidget);

      final selection = host.container.read(librarySelectionProvider.notifier);
      selection.toggle(host.h.tracks[1]);
      await tester.pump();
      selection.setExpanded(true);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(SelectionPanel), findsOneWidget);
      expect(host.container.read(librarySelectionProvider).expanded, isTrue);

      // 1. Back collapses the queue selection panel (aboveNowPlaying).
      await tester.binding.handlePopRoute();
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(host.container.read(librarySelectionProvider).expanded, isFalse);
      expect(find.byType(QueueSheetPage), findsOneWidget);
      expect(panelState(tester).stage, 1);

      // 2. Back closes the queue route.
      await tester.binding.handlePopRoute();
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(QueueSheetPage), findsNothing);
      expect(panelState(tester).stage, 1);

      // 3. Back closes the player panel; the page below stays.
      await tester.binding.handlePopRoute();
      await tester.pump();
      await settlePanel(tester);
      expect(panelState(tester).stage, 0);
      expect(find.byType(MobileNowPlaying), findsNothing);
      expect(find.text('Library row 0'), findsOneWidget);

      selection.clear();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'expanded dock selection panel behind open player panel yields to panel first',
    (tester) async {
      final host = await pumpPlayerPanel(
        tester,
        selectionBar: const LibrarySelectionBar(docked: true),
      );
      final selection = host.container.read(librarySelectionProvider.notifier);
      selection.toggle(host.h.tracks[1]);
      await tester.pump();
      selection.setExpanded(true);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(host.container.read(librarySelectionProvider).expanded, isTrue);

      // Open the player panel over the expanded dock selection panel.
      panelState(tester).goTo(1);
      await tester.pump();
      await settlePanel(tester);
      expect(panelState(tester).stage, 1);

      // First Back closes the player panel, not the hidden dock selection panel.
      await tester.binding.handlePopRoute();
      await tester.pump();
      await settlePanel(tester);
      expect(panelState(tester).stage, 0);
      expect(host.container.read(librarySelectionProvider).expanded, isTrue);

      // Second Back collapses the now-visible dock selection panel.
      await tester.binding.handlePopRoute();
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(host.container.read(librarySelectionProvider).expanded, isFalse);

      selection.clear();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
