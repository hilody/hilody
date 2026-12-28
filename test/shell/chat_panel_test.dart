import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/ai_extension.dart';
import 'package:hilody/src/ai/ui/chat_host.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/chat_view_state.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/state/chat_view/page_suggestions.dart';
import 'package:hilody/src/ai/ui/history_page.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/ai/ui/chat_surface.dart';
import 'package:hilody/src/screens/now_playing/now_playing_path.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/screens/screens_extension.dart';
import 'package:hilody/src/ai/state/chat_return.dart';
import 'package:hilody/src/plugins/domain/plugin_page_location.dart';
import 'package:hilody/src/shell/state/right_panel.dart';
import 'package:hilody/src/shell/ui/right_panel/right_panel_host.dart'
    show rightPanelFrameKey;
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ui/support/chat_ui_support.dart';
import '../support/app_harness.dart';
import '../support/async_settle.dart';
import '../support/icon_button_finders.dart';
import '../support/memory_settings_store.dart';
import '../support/nav_fixture.dart';
import 'support/desktop_now_playing_host.dart';
import 'support/player_panel_harness.dart' show panelState;

/// A minimal library tab + album detail route so `_isLibraryDetail` runs
/// without starting background library scanners.
class _LibraryAlbumProbe implements HilodyExtension {
  const _LibraryAlbumProbe();
  @override
  String get id => 'library_album_probe';
  @override
  void register(ExtensionRegistry r) => r
    ..addNavItem(
      NavItem(
        id: 'library',
        path: '/library',
        icon: KIcons.placeholder,
        selectedIcon: KIcons.placeholder,
        label: (_) => 'Library',
        order: 20,
        mobileTab: true,
        mobileOrder: 20,
      ),
    )
    ..addRoute(
      GoRoute(
        path: '/library',
        redirect: (_, state) =>
            state.uri.path == '/library' ? '/library/songs' : null,
        routes: [
          GoRoute(
            path: 'songs',
            builder: (_, _) => const Center(child: Text('songs')),
          ),
          GoRoute(
            path: 'albums/:album',
            builder: (_, _) => const Center(child: Text('album detail')),
          ),
        ],
      ),
    );
}

/// A shell tab whose page shows its `extra`, to prove what a return restores.
class _Probe implements HilodyExtension {
  const _Probe();
  @override
  String get id => 'probe';
  @override
  void register(ExtensionRegistry r) => r
    ..addNavItem(
      NavItem(
        id: 'probe',
        path: '/probe',
        icon: KIcons.placeholder,
        selectedIcon: KIcons.placeholder,
        label: (_) => 'Probe',
        order: 300,
      ),
    )
    ..addRoute(
      GoRoute(
        path: '/probe',
        builder: (_, state) => Scaffold(
          body: Column(
            children: [
              const PageHeader(title: 'Probe'),
              Text('probe ${state.uri.query} ${state.extra}'),
            ],
          ),
        ),
      ),
    );
}

const _chatTip = 'AI chat (Ctrl+J)';
const _greeting = 'What do you want to ask about your music?';

RightPanelKind _kind(DesktopHost host) =>
    host.container.read(rightPanelProvider);

Future<void> _settle(WidgetTester tester, DesktopHost host) async {
  await tester.pump();
  await settleSlide(tester);
  await settleIo(tester);
}

Future<void> _ctrl(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

/// The whole app (router, AppShell) with the AI extension and a stand-in chat
/// session, at [width].
Future<(ProviderContainer, FakeChatSession)> _pumpApp(
  WidgetTester tester, {
  required double width,
  MemorySettingsStore? settings,
  List<HilodyExtension>? extensions,
  NowPlaying nowPlaying = NowPlaying.none,
}) async {
  final session = FakeChatSession();
  final container = await pumpHilodyApp(
    tester,
    extensions: extensions ?? [const NavFixture(), const AiExtension()],
    width: width,
    settings: settings,
    nowPlaying: nowPlaying,
    overrides: [
      ...chatUiOverrides(session: session),
      chatHostOverride,
    ],
  );
  return (container, session);
}

/// Locations of the router's stack, top last.
List<String> _stack(ProviderContainer c) => [
  for (final m
      in c.read(routerProvider).routerDelegate.currentConfiguration.matches)
    m.matchedLocation,
];

Future<void> _resize(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 800);
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// The chat's slide starts at its first moving frame: one long pump alone
/// would not finish it.
const _oneFrame = Duration(milliseconds: 16);

void main() {
  group('desktop', () {
    testWidgets('desktop AI button toggles the chat panel', (tester) async {
      final host = await pumpDesktopShell(tester);
      expect(_kind(host), RightPanelKind.closed);
      await tester.tap(byAnyIconButton(_chatTip));
      await _settle(tester, host);
      expect(_kind(host), RightPanelKind.chat);
      expect(find.byType(ChatSurface), findsOneWidget);
      expect(find.text(_greeting), findsOneWidget);
      await tester.tap(byAnyIconButton(_chatTip));
      await _settle(tester, host);
      expect(_kind(host), RightPanelKind.closed);
      expect(find.byType(ChatSurface), findsNothing);
    });

    testWidgets('the panel closes with its own close button', (tester) async {
      final host = await pumpDesktopShell(tester, withChat: true);
      await tester.tap(byIconButton('Close panel (Ctrl+J)'));
      await _settle(tester, host);
      expect(_kind(host), RightPanelKind.closed);
    });

    testWidgets('AI button shown when an extension adds a top-bar action', (
      tester,
    ) async {
      final registry = ExtensionRegistry()
        ..addTopBarAction(
          TopBarAction(
            id: 'extra',
            order: 1,
            builder: (_) => const Text('extra action'),
          ),
        );
      final host = await pumpDesktopShell(tester, registry: registry);
      expect(find.text('extra action'), findsOneWidget);
      expect(byAnyIconButton(_chatTip), findsOneWidget);
      await tester.tap(byAnyIconButton(_chatTip));
      await _settle(tester, host);
      expect(_kind(host), RightPanelKind.chat);
    });

    testWidgets('Ctrl+J toggles, Ctrl+Shift+O opens the panel with a new '
        'conversation', (tester) async {
      final host = await pumpDesktopShell(tester);
      await _ctrl(tester, LogicalKeyboardKey.keyJ);
      expect(_kind(host), RightPanelKind.chat);
      await _ctrl(tester, LogicalKeyboardKey.keyJ);
      expect(_kind(host), RightPanelKind.closed);
      await _settle(tester, host);

      // The open conversation already has messages: Ctrl+Shift+O starts
      // another one, opens the panel and asks for the cursor.
      host.chat.used.add(1);
      await _ctrl(tester, LogicalKeyboardKey.keyO, shift: true);
      await _settle(tester, host);
      expect(_kind(host), RightPanelKind.chat);
      expect(host.chat.calls, contains('new'));
      expect(host.container.read(chatSessionProvider).conversationId, 2);
      // The mounted composer takes the cursor request and consumes it.
      expect(host.container.read(composerFocusRequestProvider), isFalse);
      final field = find.descendant(
        of: find.byType(ChatSurface),
        matching: find.byType(EditableText),
      );
      expect(
        tester.widget<EditableText>(field.first).focusNode.hasFocus,
        isTrue,
      );
      // Without Shift it is not the shortcut.
      await _ctrl(tester, LogicalKeyboardKey.keyO);
      expect(host.chat.calls.where((c) => c == 'new'), hasLength(1));
    });

    testWidgets('the chat keeps its draft and view state across Ctrl+J', (
      tester,
    ) async {
      final host = await pumpDesktopShell(tester, withChat: true);
      host.container
          .read(composerDraftProvider.notifier)
          .set(const TextEditingValue(text: 'half a question'));
      host.container.read(chatViewProvider.notifier).openHistory();
      await _settle(tester, host);
      await _ctrl(tester, LogicalKeyboardKey.keyJ);
      await _settle(tester, host);
      expect(_kind(host), RightPanelKind.closed);
      await _ctrl(tester, LogicalKeyboardKey.keyJ);
      await _settle(tester, host);
      expect(
        host.container.read(composerDraftProvider).text,
        'half a question',
      );
      expect(host.container.read(chatViewProvider).historyOpen, isTrue);
    });

    testWidgets('queue and chat swap, the chat state is kept', (tester) async {
      final host = await pumpDesktopShell(tester, withChat: true);
      host.container.read(chatViewProvider.notifier).openHistory();
      await _settle(tester, host);
      host.container
          .read(rightPanelProvider.notifier)
          .show(RightPanelKind.queue);
      await _settle(tester, host);
      expect(find.byType(ChatSurface), findsNothing);
      host.container
          .read(rightPanelProvider.notifier)
          .show(RightPanelKind.chat);
      await _settle(tester, host);
      expect(find.byKey(chatHistoryPageKey), findsOneWidget);
    });

    testWidgets('restored chat panel does not create the player during the '
        'first build', (tester) async {
      final host = await pumpDesktopShell(
        tester,
        play: false,
        playerPhase: PlayerPhase.notCreated,
        savedSettings: {'shell.right_panel': 'chat'},
      );
      expect(_kind(host), RightPanelKind.chat);
      // The state may have changed after the last frame: draw it first.
      await tester.pump();
      // The panel's room is kept, its content waits for the player.
      expect(find.byType(ChatSurface), findsNothing);
      expect(
        tester.getSize(find.byKey(rightPanelFrameKey)).width,
        greaterThan(0),
      );
      await tester.runAsync(
        () =>
            host.container.read(playerPhaseProvider.notifier).attach(host.h.c),
      );
      await _settle(tester, host);
      expect(find.byType(ChatSurface), findsOneWidget);
    });

    testWidgets('Esc on History with nothing focused returns to the '
        'conversation', (tester) async {
      final host = await pumpDesktopShell(tester, withChat: true);
      host.container.read(chatViewProvider.notifier).openHistory();
      await _settle(tester, host);
      expect(find.byKey(chatHistoryPageKey), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester, host);
      expect(host.container.read(chatViewProvider).historyOpen, isFalse);
      expect(find.byKey(chatHistoryPageKey), findsNothing);
      expect(_kind(host), RightPanelKind.chat);
    });

    testWidgets('Esc closes the chat options one layer at a time and keeps '
        'the panel', (tester) async {
      final host = await pumpDesktopShell(tester, withChat: true);
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is Tooltip &&
              (w.message ?? '').startsWith('Options for this chat:'),
        ),
      );
      await _settle(tester, host);
      await tester.tap(find.text('AI service'));
      await _settle(tester, host);
      expect(find.text('Add an AI service…'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester, host);
      expect(find.text('Add an AI service…'), findsNothing);
      expect(find.text('Options for this chat'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester, host);
      expect(find.text('Options for this chat'), findsNothing);
      expect(_kind(host), RightPanelKind.chat);
    });

    testWidgets('Esc cancels a rename before anything else', (tester) async {
      final host = await pumpDesktopShell(tester, withChat: true);
      host.container.read(chatViewProvider.notifier).startRename('x');
      await _settle(tester, host);
      // Nothing inside the text field has focus: the shell takes the key.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester, host);
      expect(host.container.read(chatViewProvider).renaming, isFalse);
      expect(_kind(host), RightPanelKind.chat);
    });
  });

  group('phone', () {
    testWidgets('mobile ✦ pushes /chat once, a second ask does not push', (
      tester,
    ) async {
      final (container, _) = await _pumpApp(tester, width: 400);
      expect(find.byType(ChatPageMobile), findsNothing);
      await tester.tap(byIconButton('AI chat'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatPageMobile), findsOneWidget);
      expect(_stack(container).where((l) => l == '/chat'), hasLength(1));
      expect(_stack(container).last, '/chat');

      // A second ask, with the page already open, changes nothing.
      openChatPage(container.read(routerProvider));
      await tester.pumpAndSettle();
      expect(_stack(container).where((l) => l == '/chat'), hasLength(1));
    });

    testWidgets('an ask with the chat below another page pops back to it', (
      tester,
    ) async {
      final (container, _) = await _pumpApp(tester, width: 400);
      final router = container.read(routerProvider);
      openChatPage(router);
      await tester.pumpAndSettle();
      unawaited(router.push('/gear'));
      await tester.pumpAndSettle();
      expect(_stack(container).last, '/gear');
      openChatPage(router);
      await tester.pumpAndSettle();
      expect(_stack(container).last, '/chat');
      expect(_stack(container).where((l) => l == '/chat'), hasLength(1));
    });

    testWidgets('a page opened from the chat returns to the chat on Back', (
      tester,
    ) async {
      final (container, _) = await _pumpApp(tester, width: 400);
      await tester.tap(byIconButton('AI chat'));
      await tester.pumpAndSettle();
      container.read(chatHostProvider).openSettings('/gear');
      await tester.pumpAndSettle();
      expect(_stack(container).last, '/gear');
      expect(find.byType(ChatPageMobile), findsNothing);

      container.read(routerProvider).pop();
      await tester.pumpAndSettle();
      expect(_stack(container).last, '/chat');
      expect(find.byType(ChatPageMobile), findsOneWidget);
    });

    group('settings opened from the chat (Settings is a shell branch)', () {
      Future<ProviderContainer> open(
        WidgetTester tester, {
        String location = '/settings/ai',
      }) async {
        final (container, _) = await _pumpApp(
          tester,
          width: 400,
          extensions: [const ScreensExtension(), const AiExtension()],
        );
        await tester.pumpAndSettle();
        await tester.tap(byIconButton('AI chat'));
        await tester.pumpAndSettle();
        container.read(chatHostProvider).openSettings(location);
        await tester.pumpAndSettle();
        expect(_stack(container).last, location.split('?').first);
        return container;
      }

      void expectChat(WidgetTester tester, ProviderContainer c) {
        expect(_stack(c).last, '/chat');
        expect(find.byType(ChatPageMobile), findsOneWidget);
        expect(c.read(chatReturnProvider), isNull);
        expect(tester.takeException(), isNull);
      }

      testWidgets('system Back shows the chat again, draft kept', (
        tester,
      ) async {
        final c = await open(tester);
        c
            .read(composerDraftProvider.notifier)
            .set(const TextEditingValue(text: 'half a question'));
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expectChat(tester, c);
        expect(c.read(composerDraftProvider).text, 'half a question');
        expect(_stack(c).where((l) => l == '/chat'), hasLength(1));
        // Back from the chat closes it onto the page it covered.
        await tester.tap(byIconButton('Minimise'));
        await tester.pumpAndSettle();
        expect(_stack(c).last, '/');
      });

      testWidgets('a plugin page opened by the composer notice returns too', (
        tester,
      ) async {
        final location = pluginPageLocation(
          'demo',
          section: pluginPageConfigSection,
        );
        final c = await open(tester, location: location);
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expectChat(tester, c);
      });

      testWidgets('the page back arrow does the same', (tester) async {
        final c = await open(tester);
        await tester.tap(byIconButton('Back'));
        await tester.pumpAndSettle();
        expectChat(tester, c);
      });

      testWidgets('a page pushed above keeps the return, wherever it lives', (
        tester,
      ) async {
        final c = await open(tester);
        unawaited(
          c
              .read(routerProvider)
              .push(pluginPageLocation('demo', section: null)),
        );
        await tester.pumpAndSettle();
        expect(c.read(chatReturnProvider), isNotNull);
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expect(_stack(c).last, '/settings/ai');
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expectChat(tester, c);
      });

      testWidgets('the page under the chat comes back with query and extra', (
        tester,
      ) async {
        final (c, _) = await _pumpApp(
          tester,
          width: 400,
          extensions: [
            const ScreensExtension(),
            const AiExtension(),
            const _Probe(),
          ],
        );
        c.read(routerProvider).go('/probe?q=abc', extra: 'hint');
        await tester.pumpAndSettle();
        await tester.tap(byIconButton('AI chat'));
        await tester.pumpAndSettle();
        c.read(chatHostProvider).openSettings('/settings/ai');
        await tester.pumpAndSettle();

        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expectChat(tester, c);
        await tester.tap(byIconButton('Minimise'));
        await tester.pumpAndSettle();
        expect(find.text('probe q=abc hint'), findsOneWidget);
      });

      testWidgets('a pushed page under the chat keeps its query too', (
        tester,
      ) async {
        final (c, _) = await _pumpApp(
          tester,
          width: 400,
          extensions: [
            const ScreensExtension(),
            const AiExtension(),
            const _Probe(),
          ],
        );
        unawaited(c.read(routerProvider).push('/probe?q=pushed', extra: 'e2'));
        await tester.pumpAndSettle();
        await tester.tap(byIconButton('AI chat'));
        await tester.pumpAndSettle();
        c.read(chatHostProvider).openSettings('/settings/ai');
        await tester.pumpAndSettle();
        await tester.tap(byIconButton('Back'));
        await tester.pumpAndSettle();
        expectChat(tester, c);
        await tester.tap(byIconButton('Minimise'));
        await tester.pumpAndSettle();
        expect(find.text('probe q=pushed e2'), findsOneWidget);
      });

      testWidgets('a library-style page closes the chat, no return', (
        tester,
      ) async {
        final (c, _) = await _pumpApp(
          tester,
          width: 400,
          extensions: [
            const ScreensExtension(),
            const AiExtension(),
            const _Probe(),
          ],
        );
        await tester.tap(byIconButton('AI chat'));
        await tester.pumpAndSettle();
        c.read(chatHostProvider).openSettings('/probe?q=see');
        await tester.pumpAndSettle();
        expect(c.read(chatReturnProvider), isNull);
        expect(_stack(c), isNot(contains('/chat')));
        expect(find.text('probe q=see null'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      for (final under in ['/settings', '/settings/ai/prompts/new']) {
        testWidgets('chat opened over $under returns to it promptly', (
          tester,
        ) async {
          final (c, _) = await _pumpApp(
            tester,
            width: 400,
            extensions: [const ScreensExtension(), const AiExtension()],
          );
          final router = c.read(routerProvider);
          router.go(under);
          await tester.pumpAndSettle();
          openChatPage(router);
          await tester.pumpAndSettle();
          c.read(chatHostProvider).openSettings('/settings/ai');
          await tester.pumpAndSettle();
          expect(_stack(c).last, '/settings/ai');

          expect(await tester.binding.handlePopRoute(), isTrue);
          // Well under the 2 s safety timeout of the wait.
          for (var i = 0; i < 5; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(_stack(c).last, '/chat');
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('go navigation away clears the return', (tester) async {
        final c = await open(tester);
        c.read(routerProvider).go('/');
        await tester.pumpAndSettle();
        expect(c.read(chatReturnProvider), isNull);
        c.read(routerProvider).go('/settings/ai');
        await tester.pumpAndSettle();
        await tester.tap(byIconButton('Back'));
        await tester.pumpAndSettle();
        expect(_stack(c), isNot(contains('/chat')));
      });

      testWidgets('a deeper page pops to the AI page, then to the chat', (
        tester,
      ) async {
        final c = await open(tester);
        unawaited(c.read(routerProvider).push('/settings/ai/prompts/new'));
        await tester.pumpAndSettle();
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expect(_stack(c).last, '/settings/ai');
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expectChat(tester, c);
      });
    });

    testWidgets('the close button pops the page', (tester) async {
      final (container, _) = await _pumpApp(tester, width: 400);
      await tester.tap(byIconButton('AI chat'));
      await tester.pumpAndSettle();
      await tester.tap(byIconButton('Minimise'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatPageMobile), findsNothing);
      expect(_stack(container), isNot(contains('/chat')));
    });

    testWidgets('the phone does not open the chat saved open on desktop', (
      tester,
    ) async {
      final settings = MemorySettingsStore();
      await settings.write('shell.right_panel', 'chat');
      final (container, _) = await _pumpApp(
        tester,
        width: 400,
        settings: settings,
      );
      await tester.pumpAndSettle();
      expect(find.byType(ChatPageMobile), findsNothing);
      expect(container.read(rightPanelProvider), RightPanelKind.closed);
    });
  });

  group('hand-over', () {
    testWidgets('narrowing with chat panel pushes /chat', (tester) async {
      final (container, _) = await _pumpApp(tester, width: 1280);
      container.read(rightPanelProvider.notifier).show(RightPanelKind.chat);
      await tester.pumpAndSettle();
      expect(find.byType(ChatSurface), findsOneWidget);
      await _resize(tester, 400);
      await tester.pumpAndSettle();
      expect(container.read(rightPanelProvider), RightPanelKind.closed);
      expect(_stack(container).last, '/chat');
      expect(find.byType(ChatPageMobile), findsOneWidget);
      expect(find.byType(ChatSurface), findsOneWidget);
    });

    testWidgets('widening with /chat on top pops it and opens the panel', (
      tester,
    ) async {
      final (container, _) = await _pumpApp(tester, width: 400);
      await tester.tap(byIconButton('AI chat'));
      await tester.pumpAndSettle();
      expect(_stack(container).last, '/chat');
      await _resize(tester, 1280);
      await tester.pumpAndSettle();
      expect(_stack(container), isNot(contains('/chat')));
      expect(container.read(rightPanelProvider), RightPanelKind.chat);
      expect(find.byType(ChatPageMobile), findsNothing);
      expect(find.byType(ChatSurface), findsOneWidget);
    });

    testWidgets('widening with /chat over Now Playing opens the panel too', (
      tester,
    ) async {
      final (container, _) = await _pumpApp(
        tester,
        width: 400,
        extensions: [const ScreensExtension(), const AiExtension()],
        nowPlaying: const NowPlaying(
          entryId: 1,
          trackId: TrackId(1),
          index: 0,
          length: 1,
        ),
      );
      final router = container.read(routerProvider);
      container.read(nowPlayingPanelProvider.notifier).open();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      openChatPage(router);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(_stack(container).last, '/chat');
      expect(container.read(nowPlayingPanelProvider).open, isTrue);
      await _resize(tester, 1280);
      await tester.pump(const Duration(seconds: 1));
      expect(_stack(container), isNot(contains('/chat')));
      expect(container.read(rightPanelProvider), RightPanelKind.chat);
      expect(container.read(nowPlayingPanelProvider).open, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Ask AI over the mobile player panel keeps the panel open when chat closes and hides the page chip',
      (tester) async {
        final (container, _) = await _pumpApp(
          tester,
          width: 400,
          extensions: [const ScreensExtension(), const AiExtension()],
          nowPlaying: const NowPlaying(
            entryId: 1,
            trackId: TrackId(1),
            index: 0,
            length: 1,
          ),
        );
        final router = container.read(routerProvider);
        container.read(nowPlayingPanelProvider.notifier).open();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(container.read(chatPageLocationProvider), nowPlayingPath);

        openChatPage(router);
        await tester.pump();
        await tester.pump(_oneFrame);
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(ChatPageMobile), findsOneWidget);
        expect(container.read(chatPageLocationProvider), nowPlayingPath);

        await tester.tap(byIconButton('Minimise'));
        await tester.pump();
        await tester.pump(_oneFrame);
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(ChatPageMobile), findsNothing);
        expect(container.read(nowPlayingPanelProvider).open, isTrue);
        expect(find.byType(MobileNowPlaying), findsOneWidget);

        // Widening to desktop restores the real page location for the desktop chip.
        await _resize(tester, 1280);
        await tester.pump(const Duration(seconds: 1));
        expect(container.read(chatPageLocationProvider), isNot(nowPlayingPath));
      },
    );

    testWidgets(
      'returning from chat settings with an album page below reopens the player panel under chat',
      (tester) async {
        final (container, _) = await _pumpApp(
          tester,
          width: 400,
          extensions: const [
            ScreensExtension(),
            AiExtension(),
            _LibraryAlbumProbe(),
          ],
          nowPlaying: const NowPlaying(
            entryId: 1,
            trackId: TrackId(1),
            index: 0,
            length: 1,
          ),
        );
        final router = container.read(routerProvider);
        final album = LibraryLocations.album(AlbumKey('art', 'alb'));
        String top() =>
            router.routerDelegate.currentConfiguration.last.matchedLocation;
        router.go('/library/songs');
        await tester.pumpAndSettle();
        unawaited(router.push(album));
        await tester.pumpAndSettle();
        expect(top(), album);

        // Open player panel over the album page, then push /chat above it.
        container.read(nowPlayingPanelProvider.notifier).open();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        openChatPage(router);
        await tester.pump();
        await tester.pump(_oneFrame);
        await tester.pump(const Duration(seconds: 1));

        // Open AI settings from chat: closes the panel and records ChatReturn.
        container.read(chatHostProvider).openSettings('/settings/ai');
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(top(), '/settings/ai');
        expect(container.read(nowPlayingPanelProvider).open, isFalse);
        expect(container.read(chatReturnProvider)?.nowPlayingOpen, isTrue);

        // Back from settings restores the album page, pushes /chat, then opens the panel.
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pump();
        var sawOpen = false;
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          // Restored without animation: fully open on the frame it opens.
          if (container.read(nowPlayingPanelProvider).open) {
            sawOpen = true;
            expect(panelState(tester).value, 1.0);
          }
        }
        expect(sawOpen, isTrue);
        expect(top(), '/chat');
        expect(container.read(nowPlayingPanelProvider).open, isTrue);

        // Closing chat reveals the open Now Playing panel; Back again returns to the album.
        await tester.tap(byIconButton('Minimise'));
        await tester.pump();
        await tester.pump(_oneFrame);
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(MobileNowPlaying), findsOneWidget);

        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 1));
        expect(find.byType(MobileNowPlaying), findsNothing);
        expect(top(), album);
      },
    );

    testWidgets('the draft and the open conversation cross the hand-over', (
      tester,
    ) async {
      final (container, session) = await _pumpApp(tester, width: 1280);
      container.read(rightPanelProvider.notifier).show(RightPanelKind.chat);
      await tester.pumpAndSettle();
      container
          .read(composerDraftProvider.notifier)
          .set(const TextEditingValue(text: 'keep me'));
      await _resize(tester, 400);
      await tester.pumpAndSettle();
      expect(container.read(composerDraftProvider).text, 'keep me');
      expect(container.read(chatSessionProvider).conversationId, 1);
      expect(session.calls, isNot(contains('new')));
    });
  });
}
