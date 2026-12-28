import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/ai_extension.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_return.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/chat_view_state.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/ui/chat_header_title.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/ai/ui/history_page.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';
import 'package:hilody/src/playback/ui/queue/queue_row.dart';
import 'package:hilody/src/shell/state/chat_place.dart';
import 'package:hilody/src/shell/state/minimised_items.dart';
import 'package:hilody/src/shell/state/right_panel.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody/src/shell/ui/minimised_fan.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ui/cards/card_harness.dart' show songsOf, toolRow, writeCall;
import '../ai/ui/support/chat_ui_support.dart';
import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/app_harness.dart';
import '../support/icon_button_finders.dart';
import 'support/minimised_support.dart';
import 'support/now_playing_route_support.dart';
import 'support/wide_dock_support.dart';

/// The chat's round button, as a person can hit it, whatever it says of the
/// answer.
final _button = find
    .descendant(
      of: buttonSlot,
      matching: find.byWidgetPredicate(
        (w) =>
            w is KIconButton &&
            RegExp(r'^AI chat(, .+)?, minimised$')
                .hasMatch(w.semanticLabel ?? ''),
      ),
    )
    .hitTestable();

/// The ✦ of a page's header.
final _star = find
    .byWidgetPredicate((w) => w is KIconButton && w.icon == KIcons.ai)
    .hitTestable();

final _page = find.byType(ChatPageMobile);

List<String> _stack(ProviderContainer c) => routeStack(c);

bool _shellOnTop(ProviderContainer c) {
  final router = c.read(routerProvider);
  var first = false;
  router.routerDelegate.navigatorKey.currentState!.popUntil((route) {
    first = route.isFirst;
    return true;
  });
  return first;
}

bool _entry(ProviderContainer c) => c
    .read(minimisedItemsProvider)
    .any((i) => i.kind == MinimisedKind.chat && i.minimised);

/// The chat waits in the button.
void _expectIn(ProviderContainer c) {
  expect(_stack(c), isNot(contains('/chat')));
  expect(_entry(c), isTrue);
  expect(_button, findsOneWidget);
}

/// The chat left and nothing of it stays.
void _expectGone(ProviderContainer c) {
  expect(_stack(c), isNot(contains('/chat')));
  expect(_shellOnTop(c), isTrue);
  expect(
    c.read(minimisedItemsProvider).map((i) => i.kind),
    isNot(contains(MinimisedKind.chat)),
  );
  expect(_button, findsNothing);
}

FakeChatSession _session(ProviderContainer c) =>
    c.read(chatSessionProvider.notifier) as FakeChatSession;

void _draft(ProviderContainer c, [String text = 'hello']) =>
    c.read(composerDraftProvider.notifier).set(TextEditingValue(text: text));

/// The chat over the Home page, with a draft to come back to.
Future<void> _openChat(WidgetTester tester, {bool draft = true}) async {
  final c = ProviderScope.containerOf(
    tester.element(find.byType(MobileDock, skipOffstage: false).first),
    listen: false,
  );
  if (draft) _draft(c);
  await tester.tap(_star.first);
  await settleFrames(tester);
  expect(_page, findsOneWidget);
}

Future<MinimisedRig> _rig(WidgetTester tester, {bool song = true}) =>
    MinimisedRig.pump(tester, SmallPlayer.card, 400, song: song);

Future<void> _down(WidgetTester tester) async {
  await tester.tap(byIconButton('Minimise'));
  await settleFrames(tester);
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settleFrames(tester);
}

Future<void> _pull(WidgetTester tester, Finder header) async {
  await tester.fling(header, const Offset(0, 500), 1500);
  await settleFrames(tester);
}

/// No chat button on any frame of the next second.
Future<void> _neverShown(WidgetTester tester, ProviderContainer c) async {
  for (var frame = 0; frame < 60; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(_button, findsNothing);
    expect(_entry(c), isFalse);
  }
}

void _still(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// Now Playing's route app with the chat's "Ask AI" entry and a queue.
Future<ProviderContainer> _routeApp(WidgetTester tester) => pumpRouteApp(
  tester,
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

Future<void> _askAiFromNowPlaying(WidgetTester tester) async {
  await tester.tap(routeMore);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Ask AI'));
  await tester.pumpAndSettle();
  expect(_page, findsOneWidget);
}

Future<void> _aiSettings(WidgetTester tester) async {
  await tester.tap(byIconButton('Chat options'));
  await settleFrames(tester);
  await tester.tap(find.text('AI settings'));
}

void main() {
  for (final motion in [true, false]) {
    final how = motion ? 'with motion' : 'with animations off';

    testWidgets('⌄ keeps the chat in the button, $how', (tester) async {
      if (!motion) _still(tester);
      final rig = await _rig(tester);
      await _openChat(tester);
      await _down(tester);
      _expectIn(rig.app.container);
      await rig.end();
    });

    testWidgets('a pull on the header keeps it too, and on the history '
        'header, $how', (tester) async {
      if (!motion) _still(tester);
      final rig = await _rig(tester);
      final c = rig.app.container;
      await _openChat(tester);
      await _pull(tester, find.byType(ChatHeaderTitle));
      _expectIn(c);

      await tester.tap(_button);
      await settleFrames(tester);
      c.read(chatViewProvider.notifier).openHistory();
      await settleFrames(tester);
      await _pull(tester, find.byType(ChatHistoryHeader));
      _expectIn(c);
      expect(c.read(chatViewProvider).historyOpen, isTrue);
      await rig.end();
    });

    testWidgets('Back while the AI answers or waits keeps it, $how', (
      tester,
    ) async {
      if (!motion) _still(tester);
      final rig = await _rig(tester);
      final c = rig.app.container;
      for (final turn in [
        TurnState.streaming,
        TurnState.runningTools,
        TurnState.awaitingConfirm,
      ]) {
        await _openChat(tester);
        _session(c).setTurn(turn);
        await _back(tester);
        _expectIn(c);
        _session(c).setTurn(TurnState.idle);
        await tester.tap(_button);
        await settleFrames(tester);
        await _back(tester);
      }
      expect(_session(c).calls, isNot(contains('stop')));
      await rig.end();
    });

    testWidgets('Back on an idle or failed chat leaves nothing, $how', (
      tester,
    ) async {
      if (!motion) _still(tester);
      final rig = await _rig(tester);
      final c = rig.app.container;
      for (final turn in [TurnState.idle, TurnState.error]) {
        await _openChat(tester);
        _session(c).setTurn(turn);
        await _back(tester);
        _expectGone(c);
        // What was typed is not thrown away, only the button's entry.
        expect(c.read(composerDraftProvider).text, 'hello');
      }
      // The same chat does stay when it is minimised.
      await _openChat(tester);
      await _down(tester);
      _expectIn(c);
      await rig.end();
    });
  }

  testWidgets('Back while renaming or in the history stays on the chat', (
    tester,
  ) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    await _openChat(tester);
    c.read(chatViewProvider.notifier).startRename('x');
    await settleFrames(tester);
    await _back(tester);
    expect(c.read(chatViewProvider).renaming, isFalse);
    expect(_stack(c), contains('/chat'));
    c.read(chatViewProvider.notifier).openHistory();
    await settleFrames(tester);
    await _back(tester);
    expect(c.read(chatViewProvider).historyOpen, isFalse);
    expect(_stack(c), contains('/chat'));
    expect(c.read(chatPlaceProvider), ChatPlace.open);
    await _back(tester);
    _expectGone(c);
    await rig.end();
  });

  testWidgets('"View" on a playlist card keeps the chat in the button', (
    tester,
  ) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    final call = writeCall('create_playlist', {
      'name': 'Rain',
      'trackIds': [1],
    });
    c.read(fakeChatMessagesProvider.notifier).set([
      toolRow(
        2,
        state: AiMessageState.done,
        parts: [
          call,
          DonePart(callId: call.id, added: songsOf(1)),
        ],
      ),
    ]);
    await _openChat(tester, draft: false);
    await tester.tap(find.text('View'));
    await settleFrames(tester);
    _expectIn(c);
    await rig.end();
  });

  testWidgets('AI settings from the chat: no button while Back leads to the '
      'chat, one once that way is dropped', (tester) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    await _openChat(tester);
    await _aiSettings(tester);
    await _neverShown(tester, c);
    expect(c.read(chatReturnProvider), isNotNull);
    expect(_stack(c), isNot(contains('/chat')));

    c.read(routerProvider).go('/');
    await settleFrames(tester);
    expect(c.read(chatReturnProvider), isNull);
    _expectIn(c);
    await rig.end();
  });

  testWidgets('Back from those settings shows the chat with no button in '
      'between', (tester) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    await _openChat(tester);
    await _aiSettings(tester);
    await settleFrames(tester);
    await tester.binding.handlePopRoute();
    await _neverShown(tester, c);
    expect(_stack(c).last, '/chat');
    expect(c.read(chatPlaceProvider), ChatPlace.open);
    await _down(tester);
    _expectIn(c);
    await rig.end();
  });

  testWidgets('AI settings from a chat opened from Now Playing leave no '
      'button either', (tester) async {
    final c = await _routeApp(tester);
    await tapPill(tester);
    await _askAiFromNowPlaying(tester);
    _draft(c);
    await _aiSettings(tester);
    await tester.pumpAndSettle();
    expect(c.read(chatReturnProvider), isNotNull);
    expect(_stack(c), isNot(contains('/chat')));
    expect(_entry(c), isFalse);
    await systemBack(tester);
    expect(_stack(c).last, '/chat');
    await unmountApp(tester);
  });

  testWidgets('any other go leaves it in the button', (tester) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    await _openChat(tester);
    c.read(routerProvider).go('/playlists');
    await settleFrames(tester);
    _expectIn(c);
    await rig.end();
  });

  testWidgets('Now Playing over the chat, closed again, keeps the chat', (
    tester,
  ) async {
    final c = await _routeApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    _draft(c);
    await tapPill(tester);
    await systemBack(tester);
    expect(_page, findsOneWidget);
    expect(c.read(chatPlaceProvider), ChatPlace.open);
    expect(_button, findsNothing);
    await unmountApp(tester);
  });

  for (final (name, turn, history) in [
    ('an idle chat', TurnState.idle, false),
    ('a busy chat', TurnState.streaming, false),
    ('a busy chat with its history open', TurnState.streaming, true),
  ]) {
    testWidgets('a link of Now Playing over $name keeps it in the button', (
      tester,
    ) async {
      final c = await _routeApp(tester);
      openChatPage(c.read(routerProvider));
      await tester.pumpAndSettle();
      _draft(c);
      _session(c).setTurn(turn);
      if (history) c.read(chatViewProvider.notifier).openHistory();
      await settleFrames(tester);
      await tapPill(tester);
      await settleFrames(tester);
      await goToFromMenu(tester, 'Eminem');
      await settleFrames(tester);
      expect(find.byType(MobileNowPlaying), findsNothing);
      _expectIn(c);
      await unmountApp(tester);
    });
  }

  testWidgets('"Go to" in the queue of the chat keeps it in the button', (
    tester,
  ) async {
    final c = await _routeApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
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
    expect(find.byType(QueuePanel), findsNothing);
    _expectIn(c);
    await unmountApp(tester);
  });

  testWidgets('the pill over a chat opened from Now Playing leaves the chat '
      'in the button under it', (tester) async {
    final c = await _routeApp(tester);
    await tapPill(tester);
    await _askAiFromNowPlaying(tester);
    _draft(c);
    await tapPill(tester);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    expect(_stack(c), isNot(contains('/chat')));
    await systemBack(tester);
    _expectIn(c);
    await unmountApp(tester);
  });

  testWidgets('the pill over a chat opened over the player panel leaves the '
      'chat in the button', (tester) async {
    final c = await _routeApp(tester);
    c.read(nowPlayingPanelProvider.notifier).open();
    await tester.pumpAndSettle();
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    _draft(c);
    expect(c.read(nowPlayingPanelProvider).open, isTrue);
    await tapPill(tester);
    expect(_stack(c), isNot(contains('/chat')));
    expect(_entry(c), isTrue);
    await systemBack(tester);
    _expectIn(c);
    await unmountApp(tester);
  });

  testWidgets('settings from the chat, staying on the edit under it: the chat '
      'is in the button', (tester) async {
    final c = await _routeApp(tester);
    await pushEdit(tester, c);
    await tester.enterText(find.byType(TextField), 'edited');
    await tapPill(tester);
    await _askAiFromNowPlaying(tester);
    _draft(c);
    await _aiSettings(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(_stack(c), isNot(contains('/chat')));
    expect(_entry(c), isTrue);
    await systemBack(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    _expectIn(c);
    await unmountApp(tester);
  });

  testWidgets('a window turned desktop drops a minimised chat', (tester) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    await _openChat(tester);
    await _down(tester);
    _expectIn(c);
    tester.view.physicalSize = const Size(1280, 800);
    await settleFrames(tester);
    expect(c.read(chatPlaceProvider), ChatPlace.away);
    expect(c.read(rightPanelProvider), RightPanelKind.closed);
    tester.view.physicalSize = const Size(400, 800);
    await settleFrames(tester);
    _expectGone(c);
    await rig.end();
  });

  testWidgets('a window turned desktop moves the open chat to the panel, and '
      'nothing waits in the button', (tester) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    await _openChat(tester);
    tester.view.physicalSize = const Size(1280, 800);
    await settleFrames(tester);
    expect(c.read(rightPanelProvider), RightPanelKind.chat);
    expect(c.read(chatPlaceProvider), ChatPlace.away);
    expect(c.read(minimisedItemsProvider), isEmpty);
    tester.view.physicalSize = const Size(400, 800);
    await settleFrames(tester);
    expect(_page, findsOneWidget);
    expect(c.read(chatPlaceProvider), ChatPlace.open);
    await _down(tester);
    _expectIn(c);
    await rig.end();
  });

  testWidgets('closing its card puts the chat away and lets the answer go on', (
    tester,
  ) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    await _openChat(tester);
    _session(c).setTurn(TurnState.streaming);
    await _down(tester);
    await tester.longPress(_button);
    await settleFrames(tester);
    await tester.tap(byIconButton('Close chat'));
    await settleFrames(tester);
    _expectGone(c);
    expect(_session(c).calls, isNot(contains('stop')));
    expect(c.read(chatSessionProvider).turnState, TurnState.streaming);
    await rig.end();
  });

  testWidgets('deleting all there is to come back to removes the button', (
    tester,
  ) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    c.read(fakeChatMessagesProvider.notifier).set([
      chatMessage(1, role: AiMessageRole.user, parts: [const TextPart('hi')]),
    ]);
    await _openChat(tester, draft: false);
    await _down(tester);
    _expectIn(c);
    c.read(fakeChatMessagesProvider.notifier).set([]);
    unawaited(_session(c).delete(1));
    await settleFrames(tester);
    _expectGone(c);
    await rig.end();
  });

  testWidgets('Back at Home leaves the app and the chat stays in the button', (
    tester,
  ) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    await _openChat(tester);
    await _down(tester);
    var left = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') left = true;
        return null;
      },
    );
    await _back(tester);
    expect(left, isTrue);
    _expectIn(c);
    await rig.end();
  });

  testWidgets('the button brings the chat back as it was, keyboard down', (
    tester,
  ) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    await _openChat(tester);
    c
        .read(chatAttachmentsProvider.notifier)
        .attach(const ChipPart(kind: ChipKind.nowPlaying));
    c.read(chatViewProvider.notifier).openHistory();
    await settleFrames(tester);
    await _pull(tester, find.byType(ChatHistoryHeader));
    _expectIn(c);

    await tester.tap(_button);
    await settleFrames(tester);
    expect(_stack(c).where((l) => l == '/chat'), hasLength(1));
    expect(_button, findsNothing);
    expect(c.read(chatViewProvider).historyOpen, isTrue);
    expect(c.read(composerDraftProvider).text, 'hello');
    expect(c.read(chatAttachmentsProvider).attached, hasLength(1));
    expect(
      FocusManager.instance.primaryFocus?.context?.widget,
      isNot(isA<EditableText>()),
    );
    expect(tester.testTextInput.isVisible, isFalse);
    await rig.end();
  });

  testWidgets('a chat with nothing in it leaves nothing', (tester) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    await _openChat(tester, draft: false);
    await _down(tester);
    _expectGone(c);
    await _openChat(tester, draft: false);
    _draft(c, '   ');
    await settleFrames(tester);
    await _down(tester);
    _expectGone(c);
    await rig.end();
  });

  for (final (what, add) in <(String, void Function(ProviderContainer))>[
    (
      'a message',
      (c) => c.read(fakeChatMessagesProvider.notifier).set([
        chatMessage(1, role: AiMessageRole.user, parts: [const TextPart('hi')]),
      ]),
    ),
    ('a draft', _draft),
    (
      'a chip',
      (c) => c
          .read(chatAttachmentsProvider.notifier)
          .attach(const ChipPart(kind: ChipKind.nowPlaying)),
    ),
    ('a running turn', (c) => _session(c).setTurn(TurnState.streaming)),
  ]) {
    testWidgets('$what alone is something to come back to', (tester) async {
      final rig = await _rig(tester);
      final c = rig.app.container;
      await _openChat(tester, draft: false);
      add(c);
      await settleFrames(tester);
      await _down(tester);
      _expectIn(c);
      await rig.end();
    });
  }

  testWidgets('the button takes the chat only once its page is gone, and says '
      'its name the first time', (tester) async {
    final rig = await _rig(tester);
    final c = rig.app.container;
    await _openChat(tester);
    await tester.tap(byIconButton('Minimise'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.read(chatPlaceProvider), ChatPlace.leaving);
    expect(_entry(c), isFalse);
    expect(_button, findsNothing);
    for (var frame = 0; frame < 50; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    _expectIn(c);
    expect(
      find.descendant(of: buttonSlot, matching: find.text('AI chat')),
      findsOneWidget,
    );
    await rig.end();
  });

  for (final web in [false, true]) {
    for (final covered in [false, true]) {
      final where = [
        if (covered) 'opened over a page on top of the shell',
        if (web) 'with a web page already in the button',
      ].join(', ');
      testWidgets('a folded dock is whole when the chat lands in it'
          '${where.isEmpty ? '' : ', $where'}', (tester) async {
        final c = await pumpHilodyApp(
          tester,
          width: 400,
          extensions: const [StatefulNav(), AiExtension()],
          overrides: [
            ...chatUiOverrides(session: FakeChatSession()),
            chatHostOverride,
            hasCurrentTrackProvider.overrideWith((ref) => true),
          ],
        );
        if (web) {
          c.read(minimisedItemsProvider.notifier).setWebPage((
            kind: MinimisedKind.web,
            id: 'x',
            name: 'a site',
            detail: null,
            status: MinimisedStatus.idle,
            minimised: true,
          ));
          await tester.pumpAndSettle();
        }
        bool folded() => tester
            .element(find.byType(MobileDock, skipOffstage: false))
            .getInheritedWidgetOfExactType<KDockFold>()!
            .folded;
        await tester.dragFrom(const Offset(200, 300), const Offset(0, -200));
        await tester.pumpAndSettle();
        expect(folded(), isTrue);
        final router = c.read(routerProvider);
        final navigator = router.routerDelegate.navigatorKey.currentState!;
        if (covered) {
          unawaited(
            navigator.push(
              MaterialPageRoute<void>(builder: (_) => const Scaffold()),
            ),
          );
          await tester.pumpAndSettle();
        }
        _draft(c);
        openChatPage(router);
        await settleFrames(tester);
        await tester.tap(byIconButton('Minimise'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        // Already whole while the page is still on its way down.
        if (!covered) expect(folded(), isFalse);
        await settleFrames(tester);
        if (covered) await _back(tester);
        expect(folded(), isFalse);
        expect(_entry(c), isTrue);
        expect(
          find
              .descendant(of: buttonSlot, matching: find.byType(KIconButton))
              .hitTestable(),
          findsOneWidget,
        );
        await unmountApp(tester);
      });
    }
  }

  for (final cards in [false, true]) {
    testWidgets('the ✕ of the ${cards ? 'cards' : 'fan'} is on the button also '
        'when the dock is still coming back', (tester) async {
      final c = await pumpHilodyApp(
        tester,
        width: 400,
        extensions: const [StatefulNav(), AiExtension()],
        overrides: [
          ...chatUiOverrides(session: FakeChatSession()),
          chatHostOverride,
          hasCurrentTrackProvider.overrideWith((ref) => true),
        ],
      );
      c.read(minimisedItemsProvider.notifier).setWebPage((
        kind: MinimisedKind.web,
        id: 'x',
        name: 'a site',
        detail: null,
        status: MinimisedStatus.idle,
        minimised: true,
      ));
      c.read(chatPlaceProvider.notifier).leaveBehind();
      _draft(c);
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(200, 300), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(200, 300), const Offset(0, 200));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final fold = tester
          .element(find.byType(MobileDock))
          .getInheritedWidgetOfExactType<KDockFold>()!;
      expect(fold.progress.value, inExclusiveRange(0.1, 0.5));
      if (cards) {
        // A real hold outlasts the way back.
        tester
            .widget<KIconButton>(
              find.descendant(
                of: buttonSlot,
                matching: find.byType(KIconButton),
              ),
            )
            .onLongPress!();
      } else {
        await tester.tap(hitButton);
      }
      await settleFrames(tester);
      final cross = find.descendant(
        of: cards
            ? find.byKey(const ValueKey('minimised-foot'))
            : find.byType(MinimisedFan),
        matching: byIconButton('Close'),
      );
      expect(
        tester.getCenter(cross),
        offsetMoreOrLessEquals(tester.getCenter(buttonSlot), epsilon: 0.5),
      );
      await unmountApp(tester);
    });
  }
}
