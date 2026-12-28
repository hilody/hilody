import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:hilody/src/ai/state/chat_view/chat_view_state.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/ai/ui/track_row.dart';
import 'package:hilody/src/library/ui/detail/artist_page.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/shell/state/minimised_items.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ui/cards/card_harness.dart' show toolRow, writeCall;
import '../ai/ui/support/chat_ui_support.dart';
import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'support/now_playing_route_support.dart';

final _row = find.byType(ChatTrackRow);

/// An answer with the song of the library, in the open chat.
Future<void> _answer(WidgetTester tester, ProviderContainer c) async {
  final call = writeCall('remove_from_queue', {
    'entryIds': [1],
  });
  c.read(fakeChatMessagesProvider.notifier).set([
    toolRow(
      2,
      state: AiMessageState.done,
      parts: [
        call,
        DonePart(
          callId: call.id,
          removed: const [
            TrackRefSnapshot(trackId: 1, title: 'Not Afraid', artist: 'Eminem'),
          ],
        ),
      ],
    ),
    chatMessage(3, parts: [const TextPart('[[t:1]]')]),
  ]);
  await tester.pumpAndSettle();
}

Future<ProviderContainer> _chat(WidgetTester tester) async {
  final c = await pumpRouteApp(tester);
  openChatPage(c.read(routerProvider));
  await tester.pumpAndSettle();
  await _answer(tester, c);
  return c;
}

/// The song menu of the answer: a long press, as on the phone.
Future<void> _menu(WidgetTester tester) async {
  await tester.longPress(_row);
  await tester.pumpAndSettle();
}

/// "Go to", then the artist, in a menu that is open.
Future<void> _goToArtist(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.text('Go to'),
    100,
    scrollable: find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Go to'));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(BottomSheet).last,
      matching: find.text('Eminem'),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectArtist(WidgetTester tester, ProviderContainer c) {
  expect(tester.takeException(), isNull);
  expect(routeStack(c), isNot(contains('/chat')));
  expect(topLocation(c), startsWith('/library/artists/'));
  expect(find.byType(ChatPageMobile), findsNothing);
  // The chat waits in the round button.
  expect(c.read(minimisedItemsProvider).single.minimised, isTrue);
}

void main() {
  testWidgets('"Go to" of a song in an answer leaves the chat for the page', (
    tester,
  ) async {
    final c = await _chat(tester);
    await _menu(tester);
    await _goToArtist(tester);
    _expectArtist(tester, c);
    await unmountApp(tester);
  });

  testWidgets('the artist in the song info of an answer does the same', (
    tester,
  ) async {
    final c = await _chat(tester);
    await _menu(tester);
    // The menu's header opens the song info.
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Not Afraid'),
      ),
    );
    await tester.pumpAndSettle();
    final artist = find.descendant(
      of: find.byType(SongInfoView),
      matching: find.text('Eminem'),
    );
    await tester.ensureVisible(artist.first);
    await tester.pumpAndSettle();
    await tester.tap(artist.first);
    await tester.pumpAndSettle();
    _expectArtist(tester, c);
    await unmountApp(tester);
  });

  testWidgets('with the history opened under the menu, "Go to" still leaves', (
    tester,
  ) async {
    final c = await _chat(tester);
    await _menu(tester);
    c.read(chatViewProvider.notifier).openHistory();
    await tester.pumpAndSettle();
    await _goToArtist(tester);
    _expectArtist(tester, c);
    await unmountApp(tester);
  });

  // The panel leaves by itself when the page under it changes: only a page
  // that is already there needs the chat to close it.
  testWidgets('a chat opened from the player panel over the artist\'s own page '
      'closes the panel too, so the page is in sight', (tester) async {
    final c = await _chat(tester);
    await _menu(tester);
    await _goToArtist(tester);
    c.read(nowPlayingPanelProvider.notifier).open();
    await tester.pumpAndSettle();
    expect(find.byType(ArtistPage).hitTestable(), findsNothing);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await _menu(tester);
    await _goToArtist(tester);
    _expectArtist(tester, c);
    expect(c.read(nowPlayingPanelProvider).open, isFalse);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(find.byType(ArtistPage).hitTestable(), findsOneWidget);
    await unmountApp(tester);
  });
}
