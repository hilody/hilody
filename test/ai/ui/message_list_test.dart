import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/state/chat_view/composer_view.dart';
import 'package:hilody/src/ai/state/chat_view/message_view.dart';
import 'package:hilody/src/ai/ui/assistant_blocks.dart';
import 'package:hilody/src/ai/ui/assistant_message.dart';
import 'package:hilody/src/ai/ui/chat_jump_button.dart';
import 'package:hilody/src/ai/ui/chat_markdown.dart';
import 'package:hilody/src/ai/ui/composer/chat_notice_card.dart';
import 'package:hilody/src/ai/ui/message_bubble.dart';
import 'package:hilody/src/ai/ui/message_list.dart';
import 'package:hilody/src/ai/ui/message_time.dart';
import 'package:hilody/src/ai/ui/tool_card.dart';
import 'package:hilody/src/ai/ui/track_row.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import 'support/chat_list_harness.dart';
import 'support/chat_ui_support.dart';

AiMessage _user(int id, String text) =>
    chatMessage(id, role: AiMessageRole.user, parts: [TextPart(text)]);

AiMessage _answer(
  int id,
  String text, {
  AiMessageState state = AiMessageState.complete,
}) => chatMessage(
  id,
  parts: [TextPart(text)],
  state: state,
  model: 'claude-sonnet-4-5',
);

/// A conversation long enough to scroll: [pairs] user/answer pairs.
List<AiMessage> _long(int pairs) => [
  for (var i = 0; i < pairs; i++) ...[
    _user(i * 2 + 1, 'question $i'),
    _answer(i * 2 + 2, 'answer $i\n\nmore of answer $i\n\nand more $i'),
  ],
];

/// A finished tool call, folded to its header.
AiMessage _tool(int id) => chatMessage(
  id,
  role: AiMessageRole.tool,
  state: AiMessageState.done,
  parts: [
    ToolCallPart.parsed(id: 'c$id', name: 'search_library', args: const {}),
    ToolResultPart(
      id: 'c$id',
      name: 'search_library',
      content: const [TextPart('{"total":1,"items":["215|Song|Artist"]}')],
    ),
  ],
);

/// Two turns, a tool card in the first.
List<AiMessage> _twoTurns({String answer = 'two'}) => [
  _user(1, 'one'),
  _tool(2),
  _answer(3, answer),
  _user(4, 'three'),
  _answer(5, 'four'),
];

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text, findRichText: true)).dy;

/// From the top of the list to the message saying [text].
double _gap(WidgetTester tester, String text) =>
    tester
        .getTopLeft(
          find.ancestor(
            of: find.text(text),
            matching: find.byType(UserMessage),
          ),
        )
        .dy -
    tester.getTopLeft(find.byType(Scrollable).first).dy;

Future<void> _openCard(WidgetTester tester) async {
  await tester.tap(
    find
        .descendant(of: find.byType(ToolCard), matching: find.byType(InkWell))
        .first,
  );
  await tester.pumpAndSettle();
}

ScrollPosition _position(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

/// The first user message in view: its text and where it sits.
({String text, double top}) _firstVisible(WidgetTester tester) {
  final finder = find.textContaining('question').first;
  final widget = tester.widget<Text>(finder);
  final text = widget.data ?? widget.textSpan!.toPlainText();
  return (text: text, top: tester.getTopLeft(finder).dy);
}

/// The list's scroll view, whatever its subclass.
final _scrollView = find.byWidgetPredicate((w) => w is CustomScrollView);

/// Sets the stored messages and stops at the first frame that has the list.
Future<void> _firstFrame(
  WidgetTester tester,
  ListSetup setup,
  List<AiMessage> messages,
) async {
  setup.data.set(messages);
  for (var i = 0; i < 5; i++) {
    await tester.pump();
    if (find.byType(ChatMessageList).evaluate().isNotEmpty) return;
  }
  fail('the list never appeared');
}

/// The first frame is at the end, and no later one moves it.
Future<void> _expectOpenAtEnd(WidgetTester tester) async {
  final pixels = _position(tester).pixels;
  expect(pixels, _position(tester).maxScrollExtent);
  for (var i = 0; i < 5; i++) {
    await tester.pump();
    expect(_position(tester).pixels, pixels);
  }
}

/// Tabs until the ring around [inside] reports focus.
Future<bool> _tabToRing(WidgetTester tester, Finder inside) async {
  final ring = find.ancestor(of: inside, matching: find.byType(KFocusRing));
  for (var i = 0; i < 30; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    if (ring.evaluate().isNotEmpty &&
        tester.widget<KFocusRing>(ring.first).focused) {
      return true;
    }
  }
  return false;
}

void main() {
  group('scrolling', () {
    testWidgets('streaming does not move a scrolled-up reader', (tester) async {
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, [
        ..._long(20),
        _answer(900, 'start', state: AiMessageState.streaming),
      ]);
      setup.session.setTurn(TurnState.streaming);
      final live = setup.container.read(fakeLiveTextProvider.notifier);
      live.set('start');
      await tester.pump();
      // Well over a screen above the end.
      final position = _position(tester);
      position.jumpTo(
        (position.pixels - 3000).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
      await tester.pump();
      final before = _firstVisible(tester);
      final pixels = _position(tester).pixels;

      for (var i = 0; i < 5; i++) {
        live.set(
          'start${'\n\nanother paragraph of streamed text' * (i + 1) * 4}',
        );
        await tester.pump();
        await tester.pump();
      }
      expect(_position(tester).pixels, pixels);
      expect(
        tester.getTopLeft(find.text(before.text)).dy,
        before.top,
        reason: 'the message under the reader stayed where it was',
      );
    });

    testWidgets('at bottom it follows new text', (tester) async {
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, [
        ..._long(20),
        _answer(900, 'start', state: AiMessageState.streaming),
      ]);
      setup.session.setTurn(TurnState.streaming);
      final live = setup.container.read(fakeLiveTextProvider.notifier);
      live.set('start');
      await tester.pump();
      await tester.pump();
      expect(_position(tester).pixels, _position(tester).maxScrollExtent);

      live.set('start${'\n\nanother paragraph of streamed text' * 30}');
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      final p = _position(tester);
      expect(p.maxScrollExtent, greaterThan(0));
      expect(p.pixels, p.maxScrollExtent);
    });

    testWidgets("the reader's new message scrolls to the end and follows", (
      tester,
    ) async {
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, _long(20));
      _position(tester).jumpTo(_position(tester).pixels - 3000);
      await tester.pump();

      await setup.setMessages(tester, [..._long(20), _user(901, 'sent')]);
      await tester.pumpAndSettle();
      expect(_position(tester).pixels, _position(tester).maxScrollExtent);

      // The reply that follows is followed too.
      await setup.setMessages(tester, [
        ..._long(20),
        _user(901, 'sent'),
        _answer(902, 'reply\n\nmore' * 20),
      ]);
      await tester.pumpAndSettle();
      expect(_position(tester).pixels, _position(tester).maxScrollExtent);
    });

    testWidgets('an older page with a user message moves nothing', (
      tester,
    ) async {
      final setup = await pumpChatList(tester);
      // The window starts inside a turn: no user message in it.
      final window = [for (var i = 100; i < 130; i++) _answer(i, 'a\n\nb $i')];
      await setup.setMessages(tester, window, hasMore: true);
      _position(tester).jumpTo(_position(tester).pixels - 1000);
      await tester.pump();
      final pixels = _position(tester).pixels;
      final id = tester
          .widget<AssistantMessage>(find.byType(AssistantMessage).first)
          .item
          .message
          .id;
      final row = find
          .byWidgetPredicate(
            (w) => w is AssistantMessage && w.item.message.id == id,
          )
          .first;
      final top = tester.getTopLeft(row).dy;

      await setup.setMessages(tester, [_user(99, 'older'), ...window]);
      await tester.pumpAndSettle();
      expect(_position(tester).pixels, pixels);
      expect(tester.getTopLeft(row).dy, top);
    });

    testWidgets('closing and opening the chat starts at the newest message', (
      tester,
    ) async {
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, _long(20));
      final position = _position(tester);
      position.jumpTo(position.pixels - 3000);
      await tester.pump();
      await tester.pump();
      expect(
        tester.widget<ChatJumpButton>(find.byType(ChatJumpButton)).visible,
        isTrue,
      );

      // Close the chat (the surface goes away), then open it again.
      final app = tester.widget<UncontrolledProviderScope>(
        find.byType(UncontrolledProviderScope),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: setup.container,
          child: const SizedBox(),
        ),
      );
      await tester.pumpWidget(app);
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }

      final p = _position(tester);
      expect(p.pixels, p.maxScrollExtent);
      expect(
        tester.widget<ChatJumpButton>(find.byType(ChatJumpButton)).visible,
        isFalse,
      );
    });

    testWidgets('open 1000-message conversation reads one page', (
      tester,
    ) async {
      final setup = await pumpChatList(tester);
      // The store answers with the newest page only; 950 older ones exist.
      await setup.setMessages(tester, _long(25), hasMore: true);
      expect(setup.data.olderRequests, 0);
      // Reading the newest page does not reach for the older ones.
      expect(find.text('and more 24', findRichText: true), findsOneWidget);
      expect(find.text('question 0'), findsNothing);

      _position(tester).jumpTo(_position(tester).minScrollExtent);
      await tester.pump();
      await tester.pump();
      expect(setup.data.olderRequests, 1);
    });
  });

  group('opening', () {
    testWidgets('a long chat is at its end in the first frame, without '
        'building all of it', (tester) async {
      final setup = await pumpChatList(tester);
      final rows = <int>{};
      debugOnRebuildDirtyWidget = (element, _) {
        final widget = element.widget;
        if (widget is UserMessage) rows.add(widget.item.message.id);
        if (widget is AssistantMessage) rows.add(widget.item.message.id);
      };
      try {
        await _firstFrame(tester, setup, _long(30));
        expect(find.text('and more 29', findRichText: true), findsOneWidget);
        expect(find.text('question 0'), findsNothing);
        await _expectOpenAtEnd(tester);
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      // About two and a half screens of the 60 messages.
      expect(rows.length, inExclusiveRange(0, 30));
    });

    testWidgets('a long last answer under a short history opens at its end', (
      tester,
    ) async {
      final setup = await pumpChatList(tester);
      await _firstFrame(tester, setup, [
        _user(1, 'question'),
        _answer(2, '${'a paragraph\n\n' * 60}the very end'),
      ]);
      expect(find.text('the very end', findRichText: true), findsOneWidget);
      expect(_position(tester).pixels, greaterThan(0));
      await _expectOpenAtEnd(tester);
    });

    testWidgets('a short chat starts at the top, and follows the end once it '
        'grows long', (tester) async {
      final setup = await pumpChatList(tester);
      await _firstFrame(tester, setup, [_user(1, 'hi'), _answer(2, 'hello')]);
      double gap() =>
          tester.getTopLeft(find.byType(UserMessage)).dy -
          tester.getTopLeft(find.byType(Scrollable).first).dy;
      expect(gap(), closeTo(KSpace.x3, 0.01));
      expect(_position(tester).pixels, 0);
      expect(_position(tester).maxScrollExtent, 0);

      // A shorter window (the keyboard) leaves the rows at the top.
      tester.view.physicalSize = const Size(1280, 600);
      await tester.pump();
      expect(gap(), closeTo(KSpace.x3, 0.01));

      await setup.setMessages(tester, [
        _user(1, 'hi'),
        _answer(2, 'hello\n\n' * 60),
      ]);
      expect(_position(tester).maxScrollExtent, greaterThan(0));
      expect(_position(tester).pixels, _position(tester).maxScrollExtent);
    });

    testWidgets('the first frame of a short chat is already the last one', (
      tester,
    ) async {
      final setup = await pumpChatList(tester, size: const Size(1280, 1600));
      await _firstFrame(tester, setup, _twoTurns());
      List<double> tops() => [
        for (final t in ['one', 'two', 'three', 'four']) _top(tester, t),
      ];
      final first = tops();
      expect(_gap(tester, 'one'), closeTo(KSpace.x3, 0.01));
      await tester.pump();
      await tester.pump();
      expect(tops(), [for (final top in first) closeTo(top, 0.01)]);
      expect(_position(tester).pixels, 0);
    });

    testWidgets('a card in a reopened short chat opens downwards', (
      tester,
    ) async {
      final setup = await pumpChatList(tester, size: const Size(1280, 1600));
      await _firstFrame(tester, setup, _twoTurns());
      await tester.pumpAndSettle();
      final card = tester.getTopLeft(find.byType(ToolCard)).dy;
      final one = _top(tester, 'one');
      final three = _top(tester, 'three');

      await _openCard(tester);
      expect(tester.getTopLeft(find.byType(ToolCard)).dy, card);
      expect(_top(tester, 'one'), one);
      expect(_top(tester, 'three'), greaterThan(three));
    });

    testWidgets('a card in the last turn of a long chat opens downwards', (
      tester,
    ) async {
      final setup = await pumpChatList(tester);
      await _firstFrame(tester, setup, [
        ..._long(20),
        _user(101, 'last question'),
        _tool(102),
        _answer(103, 'a line\n\n' * 10),
      ]);
      // Off the end, so the list does not follow the growth.
      _position(tester).jumpTo(_position(tester).maxScrollExtent - 100);
      await tester.pumpAndSettle();
      final card = tester.getTopLeft(find.byType(ToolCard)).dy;
      final question = _top(tester, 'last question');

      await _openCard(tester);
      expect(tester.getTopLeft(find.byType(ToolCard)).dy, card);
      expect(_top(tester, 'last question'), question);
    });

    testWidgets('rows that went leave no gap above a short chat', (
      tester,
    ) async {
      final setup = await pumpChatList(tester, size: const Size(1280, 1600));
      await _firstFrame(tester, setup, _twoTurns());
      await tester.pumpAndSettle();
      // An old turn is stored as text only: its tool row goes.
      await setup.setMessages(tester, [
        for (final m in _twoTurns())
          if (m.id != 2) m,
      ]);
      expect(_gap(tester, 'one'), closeTo(KSpace.x3, 0.01));
    });

    for (final scrolledUp in [false, true]) {
      testWidgets('opened in a low window that grows, it starts at the top'
          '${scrolledUp ? ', also when scrolled up' : ''}', (tester) async {
        final setup = await pumpChatList(tester, size: const Size(1280, 500));
        await _firstFrame(tester, setup, _long(4));
        await tester.pumpAndSettle();
        expect(_position(tester).pixels, _position(tester).maxScrollExtent);
        if (scrolledUp) {
          _position(tester).jumpTo(_position(tester).minScrollExtent);
          await tester.pumpAndSettle();
        }

        // Out of range for a moment, it would start a spring inside the layout.
        tester.view.physicalSize = const Size(1280, 2000);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(_position(tester).activity, isA<IdleScrollActivity>());
        await tester.pumpAndSettle();
        expect(_gap(tester, 'question 0'), closeTo(KSpace.x3, 0.01));
        expect(_position(tester).pixels, 0);
        expect(_position(tester).maxScrollExtent, 0);
      });
    }

    testWidgets('a chat that fitted stays laid out from the top', (
      tester,
    ) async {
      final setup = await pumpChatList(tester, size: const Size(1280, 1600));
      await _firstFrame(tester, setup, _twoTurns(answer: 'two\n\n' * 20));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(1280, 500);
      await tester.pumpAndSettle();
      _position(tester).jumpTo(_position(tester).minScrollExtent);
      await tester.pumpAndSettle();
      final card = tester.getTopLeft(find.byType(ToolCard)).dy;

      await _openCard(tester);
      expect(tester.getTopLeft(find.byType(ToolCard)).dy, card);
    });
  });

  group('following the end', () {
    // A finished conversation, at the end, with a streaming answer whose text
    // can grow to change the content extent.
    Future<({ListSetup setup, FakeLiveText live})> open(
      WidgetTester tester,
    ) async {
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, [
        ..._long(20),
        _answer(900, 'start', state: AiMessageState.streaming),
      ]);
      setup.session.setTurn(TurnState.streaming);
      final live = setup.container.read(fakeLiveTextProvider.notifier);
      live.set('start');
      await tester.pump();
      await tester.pump();
      return (setup: setup, live: live);
    }

    Future<void> grow(WidgetTester tester, FakeLiveText live, int n) async {
      live.set('start${'\n\nanother paragraph of streamed text' * n}');
      for (var i = 0; i < 3; i++) {
        await tester.pump();
      }
    }

    // The streaming dots never stop animating: pump a fixed time instead.
    Future<void> settle(WidgetTester tester) =>
        tester.pump(const Duration(seconds: 2)).then((_) async {
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
        });

    bool jumpVisible(WidgetTester tester) =>
        tester.widget<ChatJumpButton>(find.byType(ChatJumpButton)).visible;

    testWidgets('a little above the end the extent change does not pull back', (
      tester,
    ) async {
      final o = await open(tester);
      final p = _position(tester);
      expect(p.pixels, p.maxScrollExtent);
      // Drag the content down by 200: the reader goes up, under one screen.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 200));
      await settle(tester);
      final pixels = p.pixels;
      expect(p.maxScrollExtent - pixels, closeTo(200, 1));
      expect(jumpVisible(tester), isFalse);

      await grow(tester, o.live, 30);
      expect(p.pixels, pixels, reason: 'the reader keeps their place');
      expect(jumpVisible(tester), isFalse);
    });

    testWidgets('at the end it keeps following growth', (tester) async {
      final o = await open(tester);
      await grow(tester, o.live, 30);
      final p = _position(tester);
      expect(p.maxScrollExtent, greaterThan(0));
      expect(p.pixels, p.maxScrollExtent);
      expect(jumpVisible(tester), isFalse);
    });

    testWidgets('more than a screen up shows the jump button', (tester) async {
      await open(tester);
      final p = _position(tester);
      p.jumpTo(p.maxScrollExtent - p.viewportDimension - 100);
      await tester.pump();
      await tester.pump();
      expect(jumpVisible(tester), isTrue);
    });

    testWidgets('the jump button shows a focus ring', (tester) async {
      await open(tester);
      final p = _position(tester);
      p.jumpTo(p.maxScrollExtent - p.viewportDimension - 100);
      await tester.pump();
      await tester.pump();
      final arrow = find.descendant(
        of: find.byType(ChatJumpButton),
        matching: find.byIcon(KIcons.arrowDown),
      );
      expect(await _tabToRing(tester, arrow), isTrue);
    });

    testWidgets('after a jump the scroll state is live again', (tester) async {
      await open(tester);
      final p = _position(tester);
      p.jumpTo(p.maxScrollExtent - p.viewportDimension - 100);
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byType(ChatJumpButton));
      await settle(tester);
      expect(jumpVisible(tester), isFalse);

      // A later scroll up is tracked (the jump flag did not stay set).
      p.jumpTo(p.maxScrollExtent - p.viewportDimension - 100);
      await tester.pump();
      await tester.pump();
      expect(jumpVisible(tester), isTrue);
    });

    testWidgets('the jump button returns to the end and follows again', (
      tester,
    ) async {
      final o = await open(tester);
      final p = _position(tester);
      p.jumpTo(p.maxScrollExtent - p.viewportDimension - 100);
      await tester.pump();
      await tester.pump();
      expect(jumpVisible(tester), isTrue);

      await tester.tap(find.byType(ChatJumpButton));
      await settle(tester);
      expect(p.pixels, p.maxScrollExtent);
      expect(jumpVisible(tester), isFalse);

      await grow(tester, o.live, 30);
      expect(p.pixels, p.maxScrollExtent);
    });
  });

  group('a finished answer in rows', () {
    final songs = [for (var i = 1; i <= 20; i++) '[[t:$i]]'].join('\n');
    final mixed = [
      'A paragraph',
      [for (var i = 8; i <= 12; i++) '$i. number $i'].join('\n'),
      '- first bullet\n- second bullet',
      '[[t:1]]',
      'between',
      songs,
      'the last words',
    ].join('\n\n');
    final known = chatMessage(
      2,
      role: AiMessageRole.tool,
      state: AiMessageState.done,
      parts: [
        ToolCallPart.parsed(id: 'c2', name: 'search_library', args: const {}),
        ToolResultPart(
          id: 'c2',
          name: 'search_library',
          content: [
            TextPart(
              '{"items":[${[for (var i = 1; i <= 20; i++) '"$i|T$i|A"'].join(',')}]}',
            ),
          ],
        ),
      ],
    );
    final library = {
      for (var i = 1; i <= 20; i++) i: fakeTrack(i, title: 'T$i'),
    };
    final items = [for (var i = 0; i < 200; i++) '- item $i'].join('\n');
    final date = find.text('14:32 · 27/11/2026');
    Finder rich(String text) => find.text(text, findRichText: true);

    testWidgets('a long one at the end is built only where it shows', (
      tester,
    ) async {
      final setup = await pumpChatList(tester);
      final before = chatBlockBuilds;
      await _firstFrame(tester, setup, [
        _user(1, 'question'),
        _tool(2),
        _answer(3, items),
      ]);
      // Rows, not the one block, and far from all 200.
      expect(chatBlockBuilds - before, inExclusiveRange(10, 100));
      expect(rich('item 199'), findsOneWidget);
      expect(byIconButton('Copy'), findsOneWidget);
      await _expectOpenAtEnd(tester);
    });

    testWidgets('looks as it did in one row', (tester) async {
      final setup = await pumpChatList(
        tester,
        size: const Size(1280, 2000),
        library: library,
      );
      final rows = [
        rich('A paragraph'),
        for (var i = 8; i <= 12; i++) ...[find.text('$i.'), rich('number $i')],
        find.text('•').first,
        find.text('•').last,
        rich('first bullet'),
        rich('second bullet'),
        find.byType(ChatTrackRow).first,
        rich('between'),
        find.byType(KCappedList),
        rich('the last words'),
        // The question has one too.
        byIconButton('Copy').last,
      ];
      List<Rect> picture() => [for (final f in rows) tester.getRect(f)];

      // One that streamed is one row, also once finished.
      for (final state in [AiMessageState.streaming, AiMessageState.complete]) {
        await setup.setMessages(tester, [
          _user(1, 'q'),
          known,
          _answer(3, mixed, state: state),
        ]);
        await tester.pumpAndSettle();
      }
      expect(find.byType(AssistantMessage), findsOneWidget);
      final one = picture();

      // Opened again, it is rows.
      await tester.pumpWidget(const SizedBox());
      final again = await pumpChatList(
        tester,
        size: const Size(1280, 2000),
        library: library,
      );
      await again.setMessages(tester, [
        _user(1, 'q'),
        known,
        _answer(3, mixed),
      ]);
      await tester.pumpAndSettle();
      expect(find.byType(AssistantMessage), findsAtLeastNWidgets(10));
      expect(picture(), one);
    });

    testWidgets('a turn that is long only as a whole is built only where it '
        'shows', (tester) async {
      final setup = await pumpChatList(tester);
      final twenty = [for (var i = 0; i < 20; i++) '- item $i'].join('\n');
      final before = chatBlockBuilds;
      await _firstFrame(tester, setup, [
        _user(1, 'question'),
        for (var i = 0; i < 4; i++) ...[
          _tool(2 + i * 2),
          _answer(3 + i * 2, twenty),
        ],
      ]);
      expect(chatBlockBuilds - before, inExclusiveRange(10, 60));
      await _expectOpenAtEnd(tester);
    });

    testWidgets('a song box keeps its scroll after it has left the screen', (
      tester,
    ) async {
      final setup = await pumpChatList(tester, library: library);
      await setup.setMessages(tester, [
        _user(1, 'q'),
        known,
        _answer(3, '$songs\n\n$items'),
      ]);
      await tester.pumpAndSettle();
      final p = _position(tester);
      Future<void> jump({required bool top}) async {
        // The far end is an estimate until its rows are built.
        for (var i = 0; i < 10; i++) {
          p.jumpTo(top ? p.minScrollExtent : p.maxScrollExtent);
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }

      double offset() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(KCappedList),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .pixels;
      await jump(top: true);
      await tester.drag(find.byType(KCappedList), const Offset(0, -150));
      await tester.pumpAndSettle();
      final scrolled = offset();
      expect(scrolled, greaterThan(0));

      await jump(top: false);
      expect(find.byType(KCappedList, skipOffstage: false), findsNothing);
      await jump(top: true);
      expect(offset(), scrolled);
      expect(find.byKey(KCappedList.topFadeKey), findsOneWidget);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('a song line loads at the height it keeps, text × $scale', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final setup = await pumpChatList(tester, library: library);
        await _firstFrame(tester, setup, [
          _user(1, 'q'),
          known,
          _answer(3, [for (var i = 1; i <= 5; i++) '[[t:$i]]'].join('\n')),
        ]);
        final row = find.byType(ChatTrackRow).first;
        expect(find.text('T1'), findsNothing);
        final loading = tester.getSize(row).height;
        await tester.pumpAndSettle();
        expect(find.text('T1'), findsOneWidget);
        expect(tester.getSize(row).height, loading);
      });
    }

    for (final up in [0.0, 1500.0]) {
      testWidgets('finishing keeps the answer and a reader $up above the end', (
        tester,
      ) async {
        final setup = await pumpChatList(tester);
        await setup.setMessages(tester, [
          _user(1, 'question'),
          _answer(2, items, state: AiMessageState.streaming),
        ]);
        await tester.pumpAndSettle();
        final p = _position(tester);
        p.jumpTo(p.maxScrollExtent - up);
        await tester.pumpAndSettle();
        final shown = find.textContaining('item ', findRichText: true);
        final listTop = tester.getTopLeft(find.byType(Scrollable).first).dy;
        var name = 'item 199';
        if (up > 0) {
          name = [
            for (var i = 0; i < shown.evaluate().length; i++)
              if (tester.getTopLeft(shown.at(i)).dy > listTop + 100)
                tester.widget<RichText>(shown.at(i)).text.toPlainText(),
          ].first;
        }
        final top = tester.getTopLeft(rich(name)).dy;
        final answer = tester.state(find.byType(AssistantBlocks));

        await setup.setMessages(tester, [
          _user(1, 'question'),
          _answer(2, items),
        ]);
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(AssistantBlocks)), same(answer));
        if (up > 0) {
          expect(tester.getTopLeft(rich(name)).dy, closeTo(top, 0.01));
        } else {
          expect(p.pixels, p.maxScrollExtent);
          expect(rich(name), findsOneWidget);
          expect(byIconButton('Copy'), findsOneWidget);
        }
      });
    }

    testWidgets('a stopped one is one message: hover, copy, try again', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final setup = await pumpChatList(tester);
      const text = 'first part\n\nsecond part\n\nthird part';
      await setup.setMessages(tester, [
        _user(1, 'hi'),
        _answer(2, text, state: AiMessageState.stopped),
      ]);
      expect(find.widgetWithText(TextButton, 'Try again'), findsOneWidget);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(rich('first part')));
      await tester.pump();
      expect(date, findsOneWidget);
      await mouse.moveTo(tester.getCenter(rich('second part')));
      await tester.pump();
      expect(date, findsOneWidget);
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(date, findsNothing);

      await tester.tap(byIconButton('Copy').last);
      await tester.pump();
      expect(copied, text);
    });
  });

  group('messages', () {
    testWidgets('dots only while streaming, static with disableAnimations', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final setup = await pumpChatList(tester, disableAnimations: true);
      await setup.setMessages(tester, [
        _user(1, 'hi'),
        _answer(2, 'partial', state: AiMessageState.streaming),
      ]);
      expect(find.semantics.byLabel('Answering'), findsNothing);
      setup.session.setTurn(TurnState.streaming);
      await tester.pump();
      expect(find.semantics.byLabel('Answering'), findsOneWidget);
      // No ticker runs: settling returns at once.
      await tester.pumpAndSettle();

      await setup.setMessages(tester, [_user(1, 'hi'), _answer(2, 'partial')]);
      setup.session.setTurn(TurnState.idle);
      await tester.pump();
      expect(find.semantics.byLabel('Answering'), findsNothing);
      handle.dispose();
    });

    testWidgets('stop shows Stopped and keeps the text', (tester) async {
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, [
        _user(1, 'hi'),
        _answer(2, 'received so far', state: AiMessageState.stopped),
      ]);
      expect(find.text('received so far', findRichText: true), findsOneWidget);
      expect(find.text('Stopped'), findsOneWidget);
    });

    testWidgets('time expands on tap', (tester) async {
      final setup = await pumpChatList(tester, size: const Size(400, 800));
      await setup.setMessages(tester, [_user(1, 'hi'), _answer(2, 'hello')]);
      expect(find.text('14:32'), findsNWidgets(2));
      await tester.tap(find.text('14:32').last);
      await tester.pump();
      expect(find.text('14:32 · 27/11/2026'), findsOneWidget);
      await tester.tap(find.text('14:32 · 27/11/2026'));
      await tester.pump();
      expect(find.text('14:32 · 27/11/2026'), findsNothing);
    });

    testWidgets('hovering a message shows the date in a narrow window', (
      tester,
    ) async {
      final setup = await pumpChatList(tester, size: const Size(400, 800));
      await setup.setMessages(tester, [_user(1, 'hi'), _answer(2, 'hello')]);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('14:32').first));
      await tester.pump();
      expect(find.text('14:32 · 27/11/2026'), findsOneWidget);
    });

    testWidgets('the time shows a focus ring and opens on focus', (
      tester,
    ) async {
      final setup = await pumpChatList(tester, size: const Size(400, 800));
      await setup.setMessages(tester, [_user(1, 'hi'), _answer(2, 'hello')]);
      // The label widens once focused, so look for the text inside the ink.
      final label = find.descendant(
        of: find.byType(MessageTime).first,
        matching: find.byType(Text),
      );
      expect(await _tabToRing(tester, label), isTrue);
      expect(find.text('14:32 · 27/11/2026'), findsOneWidget);
    });

    testWidgets('the footer names the model after the time', (tester) async {
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, [_user(1, 'hi'), _answer(2, 'hello')]);
      expect(find.text('claude-sonnet-4-5'), findsOneWidget);
    });

    testWidgets('copy puts text on the clipboard', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, [
        _user(1, 'my question'),
        _answer(2, 'the answer'),
      ]);
      await tester.tap(byIconButton('Copy').first);
      await tester.pump();
      expect(copied, 'my question');
      await tester.tap(byIconButton('Copy').last);
      await tester.pump();
      expect(copied, 'the answer');
    });

    testWidgets('a refused clipboard is said', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            throw PlatformException(code: 'denied');
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, [_user(1, 'my question')]);
      await tester.tap(byIconButton('Copy').first);
      await tester.pump();
      expect(tester.takeException(), isNotNull);
      expect(find.text('Could not copy'), findsOneWidget);
    });

    testWidgets('plugin switch divider shown', (tester) async {
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, [
        _user(1, 'hi'),
        _answer(2, 'hello'),
        chatMessage(
          3,
          role: AiMessageRole.event,
          parts: const [
            EventPart.pluginSwitch(fromName: 'Claude', toName: 'Gemini'),
          ],
        ),
        _user(4, 'again'),
        chatMessage(
          5,
          parts: [const TextPart('ok')],
          model: 'gemini-2.5-flash',
        ),
      ]);
      expect(
        find.text('From here on: Gemini · gemini-2.5-flash'),
        findsOneWidget,
      );
    });

    testWidgets('a failed read shows a notice with a retry, not a blank body', (
      tester,
    ) async {
      await pumpChatList(tester, failMessages: true);
      expect(find.text('Could not load this conversation.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });
  });

  group('cut off by closing', () {
    final cut = chatMessage(
      7,
      parts: const [ErrorPart(code: 'cutOffByClose', kind: 'closed')],
      state: AiMessageState.stopped,
      liveText: 'Jazz began in New Orleans',
    );

    testWidgets('the received text stays on screen', (tester) async {
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, [_user(1, 'history of jazz'), cut]);
      await tester.pump();
      expect(find.textContaining('Jazz began in New Orleans'), findsWidgets);
    });

    test('displayText: stored text, else live text when not streaming', () {
      expect(displayText(cut), 'Jazz began in New Orleans');
      expect(displayText(_answer(1, 'stored')), 'stored');
      final streaming = chatMessage(
        2,
        state: AiMessageState.streaming,
        liveText: 'partial',
      );
      expect(displayText(streaming), '');
      expect(displayText(chatMessage(3)), '');
    });
  });

  group('the notice card', () {
    Rect card(WidgetTester tester) => tester.getRect(
      find
          .descendant(
            of: find.byType(ChatNoticeCard),
            matching: find.byType(Material),
          )
          .first,
    );

    Future<void> show(WidgetTester tester, ListSetup setup) async {
      setup.container
          .read(composerSendNoticeProvider.notifier)
          .set(const NoticeSendFailed());
      await tester.pumpAndSettle();
    }

    for (final scale in [1.0, 2.0]) {
      testWidgets('at the end the last message stays above it, text $scale', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final setup = await pumpChatList(tester, size: const Size(400, 800));
        await setup.setMessages(tester, [
          ..._long(20),
          _user(900, 'the very last question'),
        ]);
        await show(tester, setup);
        final p = _position(tester);
        expect(p.pixels, p.maxScrollExtent);
        expect(
          tester.getRect(find.text('the very last question')).bottom,
          lessThanOrEqualTo(card(tester).top),
        );
      });
    }

    testWidgets('a reader scrolled up is not moved, and the jump button sits '
        'above the card', (tester) async {
      final setup = await pumpChatList(tester, size: const Size(400, 800));
      await setup.setMessages(tester, _long(20));
      final p = _position(tester);
      p.jumpTo(p.maxScrollExtent - p.viewportDimension - 100);
      await tester.pumpAndSettle();
      final pixels = p.pixels;
      await show(tester, setup);
      expect(p.pixels, pixels);
      expect(
        tester
            .getRect(
              find.descendant(
                of: find.byType(ChatJumpButton),
                matching: find.byIcon(KIcons.arrowDown),
              ),
            )
            .bottom,
        lessThanOrEqualTo(card(tester).top),
      );
    });
  });

  group('the keyboard on a drag of the messages', () {
    FocusNode focusOf(WidgetTester tester) =>
        tester.widget<TextField>(find.byType(TextField)).focusNode!;

    for (final (draft, keeps) in [('', false), ('half a question', true)]) {
      testWidgets(keeps ? 'a draft keeps it' : 'an empty box closes it', (
        tester,
      ) async {
        final setup = await pumpChatList(tester, size: const Size(400, 800));
        await setup.setMessages(tester, _long(20));
        await tester.tap(find.byType(TextField));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), draft);
        await tester.pumpAndSettle();
        expect(focusOf(tester).hasFocus, isTrue);
        await tester.drag(_scrollView, const Offset(0, 200));
        await tester.pumpAndSettle();
        expect(focusOf(tester).hasFocus, keeps);
      });
    }

    for (final up in [0.0, 1000.0]) {
      testWidgets('typing and clearing keeps the place, $up above the end', (
        tester,
      ) async {
        final setup = await pumpChatList(tester, size: const Size(400, 800));
        await setup.setMessages(tester, _long(20));
        await tester.tap(find.byType(TextField));
        await tester.pumpAndSettle();
        final p = _position(tester);
        p.jumpTo(p.maxScrollExtent - up);
        await tester.pumpAndSettle();
        final pixels = p.pixels;
        for (final text in ['a', '']) {
          await tester.enterText(find.byType(TextField), text);
          await tester.pumpAndSettle();
          expect(_position(tester).pixels, pixels, reason: 'after "$text"');
        }
      });
    }

    testWidgets('a new bottom inset does not rebuild the list', (tester) async {
      final setup = await pumpChatList(tester, size: const Size(400, 800));
      await setup.setMessages(tester, _long(20));
      final list = tester.widget(_scrollView);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      expect(tester.widget(_scrollView), same(list));
    });
  });

  group('try again after a stop', () {
    AiMessage stopped(int id) =>
        _answer(id, 'cut answer $id', state: AiMessageState.stopped);
    final button = find.widgetWithText(TextButton, 'Try again');

    testWidgets('only on the newest turn row, and one tap is one retry', (
      tester,
    ) async {
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, [_user(1, 'hi'), stopped(2)]);
      expect(button, findsOneWidget);
      final gate = setup.session.retryGate = Completer<void>();
      await tester.tap(button);
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
      expect(setup.session.calls.where((c) => c == 'retry'), hasLength(1));
      gate.complete();
      await tester.pump();

      await setup.setMessages(tester, [
        _user(1, 'hi'),
        stopped(2),
        _user(3, 'next'),
      ]);
      expect(find.text('Stopped'), findsOneWidget);
      expect(button, findsNothing);
    });

    testWidgets('not while a turn runs', (tester) async {
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, [_user(1, 'hi'), stopped(2)]);
      setup.session.setTurn(TurnState.streaming);
      await tester.pump();
      expect(button, findsNothing);
    });

    testWidgets('not above an error card that offers it', (tester) async {
      final setup = await pumpChatList(tester);
      await setup.setMessages(tester, [
        _user(1, 'hi'),
        chatMessage(
          2,
          parts: const [
            TextPart('partial'),
            ErrorPart(code: 'cutOffByClose', kind: 'closed'),
          ],
          state: AiMessageState.stopped,
        ),
      ]);
      expect(find.text('Stopped'), findsOneWidget);
      // The card's own button is the only one.
      expect(button, findsNothing);
    });

    test('a newer answer of the same turn replaces the cut one', () {
      List<int> drawn(List<AiMessage> rows) => [
        for (final i in chatItemsOf(rows))
          if (i is ChatAssistantItem) i.message.id,
      ];
      expect(drawn([_user(1, 'hi'), stopped(2), _answer(3, 'again')]), [3]);
      expect(drawn([_user(1, 'hi'), stopped(2), _user(3, 'other')]), [2]);
      expect(
        drawn([_user(1, 'a'), stopped(2), _user(3, 'b'), _answer(4, 'x')]),
        [2, 4],
      );
      // A retry that failed, or was stopped before any text, replaces nothing.
      for (final state in [AiMessageState.error, AiMessageState.stopped]) {
        expect(
          drawn([_user(1, 'hi'), stopped(2), _answer(3, '', state: state)]),
          contains(2),
        );
      }
      for (final retry in [
        _answer(3, '', state: AiMessageState.streaming),
        _answer(3, 'half', state: AiMessageState.stopped),
      ]) {
        expect(drawn([_user(1, 'hi'), stopped(2), retry]), [3]);
      }
      // A round that only called a tool is complete without text: it hides the
      // cut text while the retry goes on, not once that has failed or stopped.
      final toolRound = _answer(3, '');
      expect(drawn([_user(1, 'hi'), stopped(2), toolRound]), isEmpty);
      for (final state in [AiMessageState.error, AiMessageState.stopped]) {
        expect(
          drawn([
            _user(1, 'hi'),
            stopped(2),
            toolRound,
            _answer(4, '', state: state),
          ]),
          contains(2),
        );
      }
      // Stops before any text do not pile up.
      final empty = [
        for (final id in [3, 4, 5])
          _answer(id, '', state: AiMessageState.stopped),
      ];
      expect(drawn([_user(1, 'hi'), stopped(2), ...empty]), [2, 5]);
    });
  });
}
