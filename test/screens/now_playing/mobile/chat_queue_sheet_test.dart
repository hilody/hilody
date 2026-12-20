import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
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
}
