import 'package:hilody/src/ai/ai_extension.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/ui/chat_header_title.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/ai/ui/chat_surface.dart';
import 'package:hilody/src/playback/ui/queue/queue_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen_header.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_title_row.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';
import 'package:hilody/src/screens/screens_extension.dart';
import 'package:hilody/src/shell/ui/desktop_now_playing_overlay.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../ai/ui/support/chat_ui_support.dart';
import '../playback/support/ui_host.dart';
import '../screens/now_playing/support/song_menu_pump.dart';
import '../support/app_harness.dart';
import '../support/async_settle.dart';
import '../support/icon_button_finders.dart';
import '../support/nav_fixture.dart';
import 'support/player_panel_harness.dart';
import 'support/pull_page_walk.dart';

final _player = find.byType(MobileNowPlaying);
final _lyrics = find.byType(LyricsScreen);
final _chat = find.byType(ChatPageMobile);

Future<void> _frames(WidgetTester t) async {
  await t.pump();
  // The chat's slide starts at its first moving frame.
  await t.pump(const Duration(milliseconds: 16));
  await t.pump(const Duration(seconds: 1));
  await settleIo(t);
}

Future<void> _lyricsPage(WidgetTester t) async {
  t.widget<MobileNowPlaying>(_player).onOpenLyrics!();
  await _frames(t);
  expect(_lyrics, findsOneWidget);
}

final _headerMore = find.descendant(
  of: find.byType(NowPlayingTitleRow),
  matching: byIconButton('More'),
);

void main() {
  testWidgets(
    'collapsing the player removes open lyrics and restores the mini player',
    (t) async {
      final host = await pumpPlayerPanel(t);
      await openNowPlaying(t);
      await _lyricsPage(t);
      host.container.read(nowPlayingPanelProvider.notifier).close();
      await _frames(t);
      expect(_lyrics, findsNothing);
      expect(panelState(t).stage, 0);
      await openNowPlaying(t);
      await _lyricsPage(t);
      await pullPageAway(
        t,
        _lyrics,
        find.byType(LyricsScreenHeader),
        _headerMore,
      );
      expect(_headerMore.hitTestable(), findsOneWidget);
    },
  );

  testWidgets('lyrics yield to desktop Now Playing and stay closed on return', (
    t,
  ) async {
    final c = await pumpHilodyApp(
      t,
      width: 599,
      extensions: const [ScreensExtension()],
      nowPlaying: const NowPlaying(
        entryId: 1,
        trackId: TrackId(1),
        index: 0,
        length: 1,
      ),
    );
    c.read(nowPlayingPanelProvider.notifier).open(animate: false);
    await _frames(t);
    await _lyricsPage(t);
    for (final (i, width) in [600.0, 1200.0, 600.0, 599.0].indexed) {
      t.view.physicalSize = Size(width, 800);
      await _frames(t);
      if (width == 1200) {
        expect(find.byType(DesktopNowPlayingOverlay), findsOneWidget);
        expect(_lyrics, findsNothing);
      } else if (i == 0) {
        expect(t.getSize(_lyrics).width, 600);
      } else {
        expect(_lyrics, findsNothing);
        expect(_player, findsOneWidget);
      }
    }
    await _lyricsPage(t);
    await pullPageAway(
      t,
      _lyrics,
      find.byType(LyricsScreenHeader),
      _headerMore,
    );
    expect(_headerMore.hitTestable(), findsOneWidget);
  });

  testWidgets(
    'AI chat moves to the right pane and back before pulling to the shell',
    (t) async {
      await pumpHilodyApp(
        t,
        width: 599,
        extensions: const [NavFixture(), AiExtension()],
        overrides: [
          ...chatUiOverrides(session: FakeChatSession()),
          chatHostOverride,
        ],
      );
      final entry = byIconButton('AI chat');
      await t.tap(entry);
      await t.pumpAndSettle();
      expect(_chat, findsOneWidget);
      for (final width in [600.0, 1200.0, 600.0, 599.0]) {
        t.view.physicalSize = Size(width, 800);
        await t.pumpAndSettle();
        expect(_chat, width == 1200 ? findsNothing : findsOneWidget);
        expect(find.byType(ChatSurface), findsOneWidget);
      }
      await pullPageAway(t, _chat, find.byType(ChatHeaderTitle), entry);
      await t.tap(entry);
      await t.pumpAndSettle();
      expect(_chat, findsOneWidget);
    },
  );

  for (final fromChat in [true, false]) {
    testWidgets(
      'Ask AI from the queue over ${fromChat ? "chat" : "Now Playing"} keeps one chat',
      (t) async {
        late final UiHost host;
        final registry = ExtensionRegistry()..install(const [AiExtension()]);
        host = await pumpPlayerPanel(
          t,
          rootRoutes: registry.routes,
          overrides: [
            routerProvider.overrideWith((ref) => host.router!),
            ...chatUiOverrides(session: FakeChatSession()),
            chatHostOverride,
            askAiEntryOverride,
          ],
        );
        await openNowPlaying(t);
        final ask = find.text('Ask AI');
        Element? original;
        if (fromChat) {
          await t.tap(byIconButton('More').first);
          await menuLoads(t, until: ask);
          await t.tap(ask);
          await _frames(t);
          original = t.element(_chat);
          expect(
            host.container.read(chatAttachmentsProvider).attached.single.kind,
            ChipKind.nowPlaying,
          );
          host.container.read(chatHostProvider).openQueue();
          await _frames(t);
        } else {
          await t.ensureVisible(byQueueCard());
          await t.pump();
          await t.tap(byQueueCard());
          await settlePanel(t);
          await settleIo(t);
        }
        await t.tap(
          find
              .descendant(
                of: find.byType(QueueRow).first,
                matching: find.byIcon(KIcons.moreVert),
              )
              .first,
        );
        final about = find.text('Ask AI about this song');
        final advanced = find.text('Advanced');
        await menuLoads(t, until: advanced);
        expect(about, findsNothing);
        await t.ensureVisible(advanced);
        await t.pump();
        await t.tap(advanced);
        await menuLoads(t, until: about);
        expect(about, findsOneWidget);
        await t.ensureVisible(about);
        await t.pump();
        expect(about.hitTestable(), findsOneWidget);
        await t.tap(about);
        await _frames(t);
        expect(
          find.byType(ChatPageMobile, skipOffstage: false),
          findsOneWidget,
        );
        expect(
          host.container
              .read(chatAttachmentsProvider)
              .attached
              .last
              .tracks
              .single
              .trackId,
          host.h.tracks.first.value,
        );
        if (fromChat) {
          // The queue sheet closed over the existing conversation.
          expect(find.byType(QueuePanel), findsNothing);
          expect(t.element(_chat), same(original));
        }
        final behind = fromChat ? _headerMore : find.byType(QueuePanel);
        await pullPageAway(t, _chat, find.byType(ChatHeaderTitle), behind);
        expect(panelState(t).stage, fromChat ? 1 : 2);
        final target = fromChat ? _headerMore : find.byType(QueueRow).first;
        expect(target.hitTestable(), findsOneWidget);
      },
    );
  }
}
