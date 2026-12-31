import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/ai_extension.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_view/chat_view_state.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/ai/ui/chat_surface.dart';
import 'package:hilody/src/ai/ui/composer/composer.dart';
import 'package:hilody/src/library/domain/ask_ai_target.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/shell/state/right_panel.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ui/support/chat_ui_support.dart';
import '../support/app_harness.dart';
import '../support/nav_fixture.dart';

const _song = AskAiTarget.song(AskAiTrack(id: 5, title: 'So What'));

/// The whole app (router, shell) with the chat and the shell's Ask AI entry.
Future<ProviderContainer> _pumpApp(
  WidgetTester tester, {
  required double width,
}) => pumpHilodyApp(
  tester,
  extensions: [const NavFixture(), const AiExtension()],
  width: width,
  overrides: [
    ...chatUiOverrides(session: FakeChatSession()),
    chatHostOverride,
    askAiEntryOverride,
  ],
);

/// Locations of the router's stack, top last.
List<String> _stack(ProviderContainer c) => [
  for (final m
      in c.read(routerProvider).routerDelegate.currentConfiguration.matches)
    m.matchedLocation,
];

Future<void> _ask(
  WidgetTester tester,
  ProviderContainer container,
  AskAiTarget target, {
  Finder? from,
}) async {
  final context = tester.element(from ?? find.byType(Scaffold).first);
  await container.read(askAiEntryProvider)!.ask(context, target);
  await tester.pumpAndSettle();
}

bool _composerFocused(WidgetTester tester) => tester
    .widget<EditableText>(
      find.descendant(
        of: find.byType(Composer),
        matching: find.byType(EditableText),
      ),
    )
    .focusNode
    .hasFocus;

void main() {
  testWidgets('desktop opens panel and writes the mention', (tester) async {
    final container = await _pumpApp(tester, width: 1280);
    expect(container.read(rightPanelProvider), RightPanelKind.closed);

    await _ask(tester, container, _song);

    expect(container.read(rightPanelProvider), RightPanelKind.chat);
    expect(find.byType(ChatSurface), findsOneWidget);
    final attached = container.read(chatAttachmentsProvider).attached;
    expect(attached.single.kind, ChipKind.song);
    expect(attached.single.tracks.single.trackId, 5);
    expect(container.read(composerDraftProvider).text, '@So What ');
    expect(_stack(container), isNot(contains('/chat')));
  });

  testWidgets('desktop swaps the queue panel to the chat', (tester) async {
    final container = await _pumpApp(tester, width: 1280);
    container.read(rightPanelProvider.notifier).show(RightPanelKind.queue);
    await tester.pumpAndSettle();

    await _ask(tester, container, const AskAiTarget.nowPlaying());

    expect(container.read(rightPanelProvider), RightPanelKind.chat);
    expect(
      container.read(chatAttachmentsProvider).attached.single.kind,
      ChipKind.nowPlaying,
    );
  });

  testWidgets('mobile pushes /chat and attaches chip', (tester) async {
    final container = await _pumpApp(tester, width: 400);
    expect(find.byType(ChatPageMobile), findsNothing);

    await _ask(tester, container, _song);

    expect(find.byType(ChatPageMobile), findsOneWidget);
    expect(_stack(container).where((l) => l == '/chat'), hasLength(1));
    expect(_stack(container).last, '/chat');
    expect(
      container.read(chatAttachmentsProvider).attached.single.kind,
      ChipKind.song,
    );
  });

  testWidgets('ask from a track row inside the chat does not push', (
    tester,
  ) async {
    final container = await _pumpApp(tester, width: 400);
    await _ask(tester, container, const AskAiTarget.nowPlaying());
    expect(_stack(container).where((l) => l == '/chat'), hasLength(1));

    // The song menu of a row in the chat asks from inside the chat page.
    await _ask(tester, container, _song, from: find.byType(ChatSurface));

    expect(_stack(container).where((l) => l == '/chat'), hasLength(1));
    expect(_stack(container).last, '/chat');
    expect(
      [
        for (final c in container.read(chatAttachmentsProvider).attached)
          c.kind,
      ],
      [ChipKind.nowPlaying, ChipKind.song],
    );
    expect(container.read(composerDraftProvider).text, '@nowplaying @So What ');
  });

  testWidgets('asking from a sheet over the chat closes the sheet first', (
    tester,
  ) async {
    final container = await _pumpApp(tester, width: 400);
    await _ask(tester, container, const AskAiTarget.nowPlaying());
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    // The chat's queue sheet: a route go_router does not list.
    unawaited(
      showKSheet<void>(
        tester.element(find.byType(ChatSurface)),
        builder: (context) =>
            const SizedBox(height: 200, child: Text('the queue')),
      ),
    );
    await tester.pumpAndSettle();

    await _ask(tester, container, _song, from: find.text('the queue'));

    expect(find.text('the queue'), findsNothing);
    expect(_stack(container).last, '/chat');
    expect(_composerFocused(tester), isTrue);
  });

  testWidgets('popping back to the chat stops once the chat is gone', (
    tester,
  ) async {
    final container = await _pumpApp(tester, width: 400);
    await _ask(tester, container, const AskAiTarget.nowPlaying());
    final router = container.read(routerProvider);
    // A sheet over the chat whose close leaves the chat and opens a page.
    unawaited(
      showKSheet<void>(
        tester.element(find.byType(ChatSurface)),
        builder: (context) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            Navigator.of(context).pop();
            router.pop();
            unawaited(
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const Text('opened on the way'),
                ),
              ),
            );
          },
          child: const SizedBox(height: 200, child: Text('the queue')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _ask(tester, container, _song, from: find.text('the queue'));

    expect(find.byType(ChatPageMobile), findsNothing);
    expect(find.text('opened on the way'), findsOneWidget);
  });

  testWidgets('asking from the second page over the chat closes both', (
    tester,
  ) async {
    final container = await _pumpApp(tester, width: 400);
    await _ask(tester, container, const AskAiTarget.nowPlaying());
    final chat = tester.element(find.byType(ChatPageMobile));
    for (final name in ['first', 'second']) {
      unawaited(
        Navigator.of(chat).push(
          MaterialPageRoute<void>(builder: (_) => Scaffold(body: Text(name))),
        ),
      );
      await tester.pumpAndSettle();
    }

    await _ask(tester, container, _song, from: find.text('second'));

    expect(find.text('second'), findsNothing);
    expect(find.text('first'), findsNothing);
    expect(tester.element(find.byType(ChatPageMobile)), same(chat));
    expect(_composerFocused(tester), isTrue);
  });

  testWidgets('a sheet that refuses to close is asked once', (tester) async {
    final container = await _pumpApp(tester, width: 400);
    await _ask(tester, container, const AskAiTarget.nowPlaying());
    var asked = 0;
    unawaited(
      showKSheet<void>(
        tester.element(find.byType(ChatSurface)),
        builder: (context) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            // Gives in later, so a loop fails the test and does not hang it.
            if (!didPop && ++asked > 5) Navigator.of(context).pop();
          },
          child: const SizedBox(height: 200, child: Text('the queue')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _ask(tester, container, _song, from: find.text('the queue'));

    expect(asked, 1);
    expect(find.text('the queue'), findsOneWidget);
  });

  testWidgets('asking twice for the same thing writes it once, after the '
      'words', (tester) async {
    final container = await _pumpApp(tester, width: 1280);
    container
        .read(composerDraftProvider.notifier)
        .set(const TextEditingValue(text: 'compare with '));
    await _ask(tester, container, _song);
    await _ask(tester, container, _song);
    expect(container.read(chatAttachmentsProvider).attached, hasLength(1));
    expect(
      container.read(composerDraftProvider).text,
      'compare with @So What ',
    );
  });

  testWidgets('history gives way to the conversation', (tester) async {
    final container = await _pumpApp(tester, width: 1280);
    await _ask(tester, container, _song);
    container.read(chatViewProvider.notifier).openHistory();
    await tester.pumpAndSettle();

    await _ask(tester, container, const AskAiTarget.nowPlaying());

    expect(container.read(chatViewProvider).historyOpen, isFalse);
  });

  testWidgets('composer focused', (tester) async {
    final container = await _pumpApp(tester, width: 1280);
    await _ask(tester, container, _song);
    // The panel slides in and the focus request waits for its first frame.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(_composerFocused(tester), isTrue);
  });
}
