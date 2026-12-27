import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/queue/queue_row.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ui/cards/card_harness.dart' show songsOf, toolRow, writeCall;
import '../ai/ui/support/chat_ui_support.dart';
import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'support/now_playing_route_support.dart';

/// Unsaved edit, the pill, Now Playing, then "Ask AI": the chat is on top.
Future<ProviderContainer> _chatOverEdit(
  WidgetTester tester, {
  bool Function()? hasTrack,
}) async {
  final c = await pumpRouteApp(
    tester,
    hasTrack: hasTrack,
    overrides: [
      askAiEntryOverride,
      queueViewProvider.overrideWith(
        (ref) => Stream.value(
          const QueueView(
            items: [QueueItem(entryId: 1, trackId: TrackId(1), sortKey: 'a')],
            current: 0,
          ),
        ),
      ),
    ],
  );
  await pushEdit(tester, c);
  await tester.enterText(find.byType(TextField), 'edited');
  await tapPill(tester);
  await tester.tap(routeMore);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Ask AI'));
  await tester.pumpAndSettle();
  expect(find.byType(ChatPageMobile), findsOneWidget);
  return c;
}

Future<void> _chatSettings(WidgetTester tester) async {
  await tester.tap(iconButton('Chat options'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('AI settings'));
  await tester.pumpAndSettle();
}

/// The card of a queue write, its "Open queue", then "Go to" of the row.
Future<void> _goToFromChatQueue(
  WidgetTester tester,
  ProviderContainer c,
) async {
  final call = writeCall('remove_from_queue', {
    'entryIds': [1],
  });
  c.read(fakeChatMessagesProvider.notifier).set([
    toolRow(
      2,
      state: AiMessageState.done,
      parts: [
        call,
        DonePart(callId: call.id, removed: songsOf(1)),
      ],
    ),
  ]);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open queue'));
  await tester.pumpAndSettle();
  await goToFromMenu(
    tester,
    'Eminem',
    more: find.descendant(
      of: find.byType(QueueRow),
      matching: find.byType(KMoreButton),
    ),
  );
}

void main() {
  testWidgets('settings from the chat: staying on the edit under Now Playing '
      'leaves the shell alone', (tester) async {
    final c = await _chatOverEdit(tester);
    await _chatSettings(tester);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(find.text('edited'), findsOneWidget);
    expect(topLocation(c), '/');
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('settings from the chat: dropping the edit goes there', (
    tester,
  ) async {
    final c = await _chatOverEdit(tester);
    await _chatSettings(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(EditPage), findsNothing);
    expect(topLocation(c), '/settings/ai');
    expect(tester.takeException(), isNull);
    await systemBack(tester);
    expect(topLocation(c), '/chat');
    await unmountApp(tester);
  });

  testWidgets('settings from the chat after the song ended: the edit still '
      'asks', (tester) async {
    var playing = true;
    final c = await _chatOverEdit(tester, hasTrack: () => playing);
    playing = false;
    c.invalidate(hasCurrentTrackProvider);
    await tester.pumpAndSettle();
    await _chatSettings(tester);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(find.text('edited'), findsOneWidget);
    expect(topLocation(c), '/');
    await unmountApp(tester);
  });

  testWidgets('"Go to" in the queue of the chat: staying on the edit goes '
      'nowhere', (tester) async {
    final c = await _chatOverEdit(tester);
    await _goToFromChatQueue(tester, c);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(find.byType(QueuePanel), findsNothing);
    expect(find.text('edited'), findsOneWidget);
    expect(topLocation(c), '/');
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('a chat straight over the shell goes to settings at once, and '
      'Back returns to it', (tester) async {
    final c = await pumpRouteApp(tester);
    final router = c.read(routerProvider);
    openChatPage(router);
    await tester.pumpAndSettle();
    final seen = <String>[];
    void record() => seen.add(topLocation(c));
    router.routerDelegate.addListener(record);
    addTearDown(() => router.routerDelegate.removeListener(record));

    await _chatSettings(tester);
    // Leaving the chat first would show the page under it on the way.
    expect(seen.toSet(), {'/settings/ai'});
    await systemBack(tester);
    expect(topLocation(c), '/chat');
    await unmountApp(tester);
  });
}
