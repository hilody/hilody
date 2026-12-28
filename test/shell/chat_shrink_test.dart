import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/ai_extension.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/ui/chat_header_title.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody/src/shell/ui/minimised_layer.dart';
import 'package:hilody/src/shell/ui/minimised_look.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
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

final _page = find.byType(ChatPageMobile);

/// The ✦ of a page's header.
final _star = find
    .byWidgetPredicate((w) => w is KIconButton && w.icon == KIcons.ai)
    .hitTestable();

/// The chat's mark in the button.
final _mark = find.descendant(of: buttonSlot, matching: find.byType(ChatMark));

/// What is cut out of the screen for the chat: the outermost clip around it.
Rect _frame(WidgetTester tester) => tester.getRect(
  find.ancestor(of: _page, matching: find.byType(ClipRRect)).last,
);

Rect _window(WidgetTester tester) =>
    Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;

FakeChatSession _session(ProviderContainer c) =>
    c.read(chatSessionProvider.notifier) as FakeChatSession;

void _draft(ProviderContainer c) => c
    .read(composerDraftProvider.notifier)
    .set(const TextEditingValue(text: 'hello'));

Future<void> _openChat(WidgetTester tester) async {
  await tester.tap(_star.first);
  await settleFrames(tester);
  expect(_page, findsOneWidget);
}

/// The app with the chat open over its Home page, a draft to come back to.
Future<MinimisedRig> _chat(WidgetTester tester, {bool draft = true}) async {
  final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
  if (draft) _draft(rig.app.container);
  await _openChat(tester);
  return rig;
}

/// Frame by frame from the chat's leaving until its page is gone: the page or
/// the button, never both, never neither, and the last frame in the button.
Future<void> _shrinks(WidgetTester tester) async {
  await tester.pump();
  var last = _frame(tester);
  for (var frame = 0; _page.evaluate().isNotEmpty; frame++) {
    expect(frame, lessThan(200));
    expect(buttonSeen(tester), isFalse);
    last = _frame(tester);
    await tester.pump(minimisedFrame);
  }
  expect(buttonSeen(tester), isTrue);
  expect(last, rectMoreOrLessEquals(tester.getRect(buttonSlot), epsilon: 1.1));
}

/// As large as the window on every frame until the page is gone.
Future<void> _slides(WidgetTester tester) async {
  await tester.pump();
  var frames = 0;
  while (_page.evaluate().isNotEmpty) {
    expect(_frame(tester), _window(tester));
    expect(++frames, lessThan(200));
    await tester.pump(minimisedFrame);
  }
  expect(frames, greaterThan(10));
}

/// The app with a page that can be scrolled, so that its dock can fold.
Future<ProviderContainer> _scrollable(WidgetTester tester) => pumpHilodyApp(
  tester,
  width: 400,
  extensions: const [StatefulNav(), AiExtension()],
  overrides: [
    ...chatUiOverrides(session: FakeChatSession()),
    chatHostOverride,
    hasCurrentTrackProvider.overrideWith((ref) => true),
  ],
);

BuildContext _overlay(ProviderContainer c) => c
    .read(routerProvider)
    .routerDelegate
    .navigatorKey
    .currentState!
    .overlay!
    .context;

/// The calculated place is where the dock has put the button.
void _expectPlace(WidgetTester tester, BuildContext context) => expect(
  minimisedRectOf(context, minimisedPlaceOf(context)),
  rectMoreOrLessEquals(tester.getRect(buttonSlot), epsilon: 0.01),
);

void main() {
  for (final (name, leave) in <(String, Future<void> Function(WidgetTester))>[
    ('⌄', (t) => t.tap(byIconButton('Minimise'))),
    (
      'a pull',
      (t) => t.fling(find.byType(ChatHeaderTitle), const Offset(0, 500), 1500),
    ),
    (
      'Back while the AI is busy',
      (t) async {
        _session(ProviderScope.containerOf(t.element(_page), listen: false))
            .setTurn(TurnState.streaming);
        await t.binding.handlePopRoute();
      },
    ),
  ]) {
    testWidgets('$name shrinks the chat into the button', (tester) async {
      final rig = await _chat(tester);
      await leave(tester);
      await _shrinks(tester);
      await rig.end();
    });
  }

  testWidgets('"View" on a card shrinks the chat into the button', (
    tester,
  ) async {
    final rig = await _chat(tester, draft: false);
    final call = writeCall('create_playlist', {
      'name': 'Rain',
      'trackIds': [1],
    });
    rig.app.container.read(fakeChatMessagesProvider.notifier).set([
      toolRow(
        2,
        state: AiMessageState.done,
        parts: [
          call,
          DonePart(callId: call.id, added: songsOf(1)),
        ],
      ),
    ]);
    await settleFrames(tester);
    await tester.tap(find.text('View'));
    await _shrinks(tester);
    await rig.end();
  });

  testWidgets('over a dock folded before, it shrinks into the button', (
    tester,
  ) async {
    final c = await _scrollable(tester);
    await tester.dragFrom(const Offset(200, 300), const Offset(0, -200));
    await tester.pumpAndSettle();
    _draft(c);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tester.tap(byIconButton('Minimise'));
    await _shrinks(tester);
    await unmountApp(tester);
  });

  testWidgets('with a web page in the button, the button stays and takes the '
      'chat\'s mark once the page is gone', (tester) async {
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    await rig.openMinimised();
    _draft(rig.app.container);
    await _openChat(tester);
    await tester.tap(byIconButton('Minimise'));
    await tester.pump();
    var last = _frame(tester);
    for (var frame = 0; _page.evaluate().isNotEmpty; frame++) {
      expect(frame, lessThan(200));
      expect(buttonSeen(tester), isTrue);
      expect(_mark, findsNothing);
      last = _frame(tester);
      await tester.pump(minimisedFrame);
    }
    expect(buttonSeen(tester), isTrue);
    expect(_mark, findsOneWidget);
    expect(
      last,
      rectMoreOrLessEquals(tester.getRect(buttonSlot), epsilon: 1.1),
    );
    await rig.end();
  });

  testWidgets('Back on an idle chat slides it down', (tester) async {
    final rig = await _chat(tester);
    await tester.binding.handlePopRoute();
    await _slides(tester);
    await rig.end();
  });

  testWidgets('a chat with nothing in it slides down', (tester) async {
    final rig = await _chat(tester, draft: false);
    await tester.tap(byIconButton('Minimise'));
    await _slides(tester);
    await rig.end();
  });

  testWidgets('leaving for the AI settings slides it down', (tester) async {
    final rig = await _chat(tester);
    await tester.tap(byIconButton('Chat options'));
    await settleFrames(tester);
    await tester.tap(find.text('AI settings'));
    await _slides(tester);
    await rig.end();
  });

  for (final panel in [false, true]) {
    final where = panel ? 'the open player panel' : 'Now Playing';
    testWidgets('over $where it slides down', (tester) async {
      final c = await pumpRouteApp(
        tester,
        overrides: [
          askAiEntryOverride,
          queueViewProvider.overrideWith(
            (ref) => Stream.value(
              const QueueView(
                items: [
                  QueueItem(entryId: 1, trackId: TrackId(1), sortKey: 'a'),
                ],
                current: 0,
              ),
            ),
          ),
        ],
      );
      if (panel) {
        c.read(nowPlayingPanelProvider.notifier).open();
        await tester.pumpAndSettle();
        openChatPage(c.read(routerProvider));
      } else {
        await tapPill(tester);
        await tester.tap(routeMore);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ask AI'));
      }
      await tester.pumpAndSettle();
      _draft(c);
      await tester.pump();
      await tester.tap(byIconButton('Minimise'));
      await _slides(tester);
      await unmountApp(tester);
    });
  }

  testWidgets('a window made wide has no place to shrink into', (tester) async {
    final rig = await _chat(tester);
    final host = rig.app.container.read(chatHostProvider);
    expect(host.placeToShrinkInto(), isNotNull);
    setView(tester, const Size(1280, 800));
    await tester.pump();
    expect(host.placeToShrinkInto(), isNull);
    await settleFrames(tester);
    await rig.end();
  });

  testWidgets('a `go` with a menu open over the chat leaves at most one frame '
      'with neither page nor button', (tester) async {
    final rig = await _chat(tester);
    await tester.tap(byIconButton('Chat options'));
    await settleFrames(tester);
    rig.app.container.read(routerProvider).go('/');
    var neither = 0;
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(minimisedFrame);
      if (_page.evaluate().isEmpty && !buttonSeen(tester)) neither++;
    }
    expect(_page, findsNothing);
    expect(buttonSeen(tester), isTrue);
    expect(neither, lessThanOrEqualTo(1));
    await rig.end();
  });

  testWidgets('left with the keyboard up, the chat is in the button once the '
      'keyboard has gone', (tester) async {
    final rig = await _chat(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);
    await settleFrames(tester);
    await tester.tap(byIconButton('Minimise'));
    await tester.pump();
    tester.view.resetViewInsets();
    await settleFrames(tester);
    expect(_page, findsNothing);
    expect(buttonSeen(tester), isTrue);
    await rig.end();
  });

  testWidgets('the button is not seen behind the keyboard or under the player '
      'panel', (tester) async {
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    await rig.minimiseChat();
    expect(buttonSeen(tester), isTrue);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);
    await settleFrames(tester);
    expect(buttonSeen(tester), isFalse);
    tester.view.resetViewInsets();
    await settleFrames(tester);
    rig.app.container.read(nowPlayingPanelProvider.notifier).open();
    await settleFrames(tester);
    expect(buttonSeen(tester), isFalse);
    await rig.end();
  });

  testWidgets('the button is not seen in a folded dock', (tester) async {
    final c = await _scrollable(tester);
    _draft(c);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tester.tap(byIconButton('Minimise'));
    await tester.pumpAndSettle();
    expect(buttonSeen(tester), isTrue);
    await tester.dragFrom(const Offset(200, 300), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(buttonSeen(tester), isFalse);
    await unmountApp(tester);
  });

  for (final style in SmallPlayer.values) {
    for (final width in [400.0, 700.0]) {
      testWidgets('the place of the button is calculated, ${style.name}, '
          '$width wide', (tester) async {
        final rig = await MinimisedRig.pump(tester, style, width);
        await rig.minimiseChat();
        _expectPlace(tester, _overlay(rig.app.container));
        // Side and bottom insets.
        setView(tester, Size(width, 800), left: 48, right: 24, bottom: 48);
        await settleFrames(tester);
        _expectPlace(tester, _overlay(rig.app.container));
        await rig.end();
      });
    }
  }

  testWidgets('on iOS the home indicator counts for less', (tester) async {
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    await rig.minimiseChat();
    setView(tester, const Size(400, 800), bottom: 34);
    await settleFrames(tester);
    _expectPlace(tester, _overlay(rig.app.container));
    await rig.end();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('right to left, the place is at the other end', (tester) async {
    setView(tester, const Size(400, 800), left: 12, right: 30);
    const button = ValueKey('button');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        builder: (_, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: const Scaffold(
          extendBody: true,
          bottomNavigationBar: MobileDock(
            bottomBar: SizedBox(height: KLayout.bottomBar),
            minimised: SizedBox.expand(key: button),
          ),
        ),
      ),
    );
    final context = tester.element(find.byType(Scaffold));
    expect(
      minimisedRectOf(context, minimisedPlaceOf(context)),
      tester.getRect(find.byKey(button)),
    );
  });
}
