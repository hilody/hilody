import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/database/database.dart' show TrackStatus;
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/playlists/playlist_providers.dart';
import 'package:hilody/src/library/ui/selection/selection_panel.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/ui/queue/queue_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import '../support/song_menu_pump.dart' show menuLoads;

List<ModalBarrier> _dimBarriers(WidgetTester tester) => tester
    .widgetList<ModalBarrier>(find.byType(ModalBarrier))
    .where((b) => (b.color?.a ?? 0) > 0.01)
    .toList();

void main() {
  for (final navigate in [true, false]) {
    testWidgets('queue over chat: navigate=$navigate', (tester) async {
      late final UiHost host;
      host = await pumpPlayerPanel(
        tester,
        play: false,
        overrides: [
          chatHostProvider.overrideWith(
            (ref) => ChatHostShell(ref, () => host.router!),
          ),
        ],
        shellRoutes: [
          GoRoute(
            path: '/library/albums/:album',
            builder: (_, _) => const Text('album page'),
          ),
        ],
        rootRoutes: [
          GoRoute(
            path: '/chat',
            builder: (_, _) => const Scaffold(body: Text('conversation')),
          ),
        ],
      );
      await host.run(tester, () async {
        await host.h.db.customStatement(
          "UPDATE tracks SET album = 'Alb', artist = 'Art One', album_title_key = 'alb', album_artist_key = 'art one' WHERE title = 'T0'",
        );
        await host.h.play();
      });
      await openNowPlaying(tester);
      unawaited(host.router!.push('/chat'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final conversation = tester.element(find.text('conversation'));
      host.container.read(chatHostProvider).openQueue();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await settleIo(tester);
      expect(find.byType(QueuePanel), findsOneWidget);
      expect(tester.getSize(find.byType(BottomSheet)).height, 873);
      expect(find.byType(StripCover), findsNothing);
      if (navigate) {
        await tester.tap(
          find
              .descendant(
                of: find.byType(QueueRow).first,
                matching: find.byIcon(KIcons.moreVert),
              )
              .first,
        );
        await menuLoads(tester, until: find.text('Go to'));
        await tester.tap(find.text('Go to'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(
          find.descendant(
            of: find.byType(BottomSheet).last,
            matching: find.text('Alb'),
          ),
        );
      } else {
        await tester.binding.handlePopRoute();
      }
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(QueuePanel), findsNothing);
      expect(host.container.read(nowPlayingPanelProvider).open, !navigate);
      if (navigate) {
        expect(find.text('album page'), findsOneWidget);
        expect(find.text('conversation', skipOffstage: false), findsNothing);
        expect(conversation.mounted, isFalse);
      } else {
        expect(tester.element(find.text('conversation')), same(conversation));
      }
    });
  }

  testWidgets(
    '1f mobile: showChatQueueSheet stacks row menu, selection menu, and Add to playlist with 0.9 recede and 1 scrim',
    (tester) async {
      late final UiHost host;
      host = await pumpPlayerPanel(
        tester,
        play: false,
        overrides: [
          chatHostProvider.overrideWith(
            (ref) => ChatHostShell(ref, () => host.router!),
          ),
        ],
        rootRoutes: [
          GoRoute(
            path: '/chat',
            builder: (_, _) => const Scaffold(body: Text('conversation')),
          ),
        ],
      );
      await host.run(tester, () async {
        await host.h.db.customStatement(
          "UPDATE tracks SET album = 'Alb', artist = 'Art One', album_title_key = 'alb', album_artist_key = 'art one' WHERE title = 'T0'",
        );
        await host.container
            .read(playlistStoreProvider)
            .createPlaylist(name: 'Chat Mix');
        await host.h.play();
      });
      await openNowPlaying(tester);
      unawaited(host.router!.push('/chat'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      host.container.read(chatHostProvider).openQueue();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await settleIo(tester);

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final queueWidth = tester.getRect(sheets.at(0)).width;

      // 1. Row menu opened from queue row ⋮ stacks over showChatQueueSheet.
      await tester.tap(
        find
            .descendant(
              of: find.byType(QueueRow).first,
              matching: find.byIcon(KIcons.moreVert),
            )
            .first,
      );
      await menuLoads(tester, until: find.text('Play this track'));
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(queueWidth * KModal.sheetRecedeScale, 0.5),
      );

      // Back closes only the row menu and returns to showChatQueueSheet.
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(sheets, findsOneWidget);
      expect(tester.getRect(sheets.at(0)).width, closeTo(queueWidth, 0.5));

      // 2. Selection menu opened from SelectionPanel stacks over showChatQueueSheet.
      host.container
          .read(librarySelectionProvider.notifier)
          .toggle(host.h.tracks.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SelectionPanel), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(SelectionPanel),
          matching: find.byIcon(KIcons.moreVert),
        ),
      );
      await menuLoads(tester, until: find.text('Shuffle'));
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(queueWidth * KModal.sheetRecedeScale, 0.5),
      );

      // Swipe down closes only selection menu.
      final topCenter = tester.getRect(sheets.last).topCenter;
      await tester.flingFrom(
        topCenter + const Offset(0, 12),
        const Offset(0, 350),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(sheets, findsOneWidget);

      // 3. Add to playlist from SelectionPanel stacks over showChatQueueSheet.
      await tester.tap(
        find.descendant(
          of: find.byType(SelectionPanel),
          matching: find.byIcon(KIcons.playlistAdd),
        ),
      );
      await settleIo(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Add to playlist'), findsOneWidget);
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(queueWidth * KModal.sheetRecedeScale, 0.5),
      );

      // Pick "Chat Mix" and tap Add -> closes picker, writes once, returns to queue sheet.
      await tester.tap(find.text('Chat Mix'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await settleIo(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Add to playlist'), findsNothing);
      expect(sheets, findsOneWidget);

      final summaries = (await tester.runAsync(
        () => host.container.read(playlistStoreProvider).watchSummaries().first,
      ))!;
      expect(
        summaries.playlists.firstWhere((p) => p.name == 'Chat Mix').trackCount,
        1,
      );

      // Clear selection and drain any throttled timer.
      host.container.read(librarySelectionProvider.notifier).clear();
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'unfavorite remote track from chat queue sheet opens confirmWithCheck centered with 1 dark barrier and Mochy parent recede',
    (tester) async {
      late final UiHost host;
      host = await pumpPlayerPanel(
        tester,
        play: false,
        overrides: [
          chatHostProvider.overrideWith(
            (ref) => ChatHostShell(ref, () => host.router!),
          ),
        ],
        rootRoutes: [
          GoRoute(
            path: '/chat',
            builder: (_, _) => const Scaffold(body: Text('conversation')),
          ),
        ],
      );
      await host.run(tester, () async {
        final trackId = host.h.tracks.first;
        await host.h.db.customStatement(
          'UPDATE tracks SET status = ? WHERE id = ?',
          [TrackStatus.remote, trackId.value],
        );
        await host.container
            .read(playlistStoreProvider)
            .addToPlaylists(
              tracks: [trackId],
              playlistUids: [PlaylistUids.favorites],
            );
        await host.h.play();
      });
      await openNowPlaying(tester);
      unawaited(host.router!.push('/chat'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      host.container.read(chatHostProvider).openQueue();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await settleIo(tester);

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final queueWidth = tester.getRect(sheets.first).width;

      // Tap filled heart on the remote track row to open confirmWithCheck.
      final heart = find
          .descendant(
            of: find.byType(QueueRow).first,
            matching: find.byIcon(KIcons.heartFilled),
          )
          .first;
      await tester.tap(heart);
      await pumpUntil(
        tester,
        () => find.byType(AlertDialog).evaluate().isNotEmpty,
        what: 'unfavorite confirm dialog',
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(sheets, findsOneWidget);
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.first).width,
        closeTo(queueWidth * KModal.sheetRecedeScale, 0.5),
      );

      // Cancel closes only the dialog; Chat Queue sheet un-recedes.
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(AlertDialog), findsNothing);
      expect(sheets, findsOneWidget);
      expect(tester.getRect(sheets.first).width, closeTo(queueWidth, 0.5));
    },
  );
}
