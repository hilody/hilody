import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/kanaru.dart';
import 'package:kanaru/src/ai/ai_extension.dart';
import 'package:kanaru/src/ai/state/chat_return.dart';
import 'package:kanaru/src/ai/ui/chat_host.dart';
import 'package:kanaru/src/ai/ui/chat_return.dart'
    show pathInStack, routerTopPath;
import 'package:kanaru/src/library/library_extension.dart';
import 'package:kanaru/src/library/state/browse/selection_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/screens/screens_extension.dart';
import 'package:kanaru/src/shell/ui/chat_host_shell.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Navigator, Size, TargetPlatform;

import '../ai/ui/support/chat_ui_support.dart';
import '../support/app_harness.dart';
import '../support/icon_button_finders.dart';

const _songs = '/library/songs';
const _album = '/library/albums/x';

final _phones = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

Finder get _ground => find.byKey(KDetailPage.groundKey);

Future<(ProviderContainer, GoRouter)> _open(
  WidgetTester tester, {
  double width = 400,
}) async {
  final container = await pumpKanaruApp(
    tester,
    extensions: const [ScreensExtension(), LibraryExtension(), AiExtension()],
    width: width,
    overrides: [
      ...chatUiOverrides(session: FakeChatSession()),
      chatHostOverride,
    ],
  );
  return (container, container.read(routerProvider));
}

Future<void> _swipe(WidgetTester tester, {double from = 30}) async {
  final g = await tester.startGesture(Offset(from, 400));
  var clock = 0;
  for (var i = 0; i < 6; i++) {
    clock += 16;
    await g.moveBy(
      const Offset(50, 0),
      timeStamp: Duration(milliseconds: clock),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  await g.up(timeStamp: Duration(milliseconds: clock));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a settings page opened from the chat has no swipe', (
    tester,
  ) async {
    final (c, router) = await _open(tester);
    router.go('/settings');
    await tester.pumpAndSettle();
    openChatPage(router);
    await tester.pumpAndSettle();
    c.read(chatHostProvider).openSettings('/settings/ai');
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/settings/ai');
    expect(_ground, findsOneWidget);
    await _swipe(tester);
    expect(routerTopPath(router), '/settings/ai');
    expect(c.read(chatReturnProvider), isNotNull);
    // Back still returns to the chat.
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/chat');
    expect(tester.takeException(), isNull);
  }, variant: _phones);

  testWidgets(
    'a library page restored after the chat keeps its list below and extra',
    (tester) async {
      final (c, router) = await _open(tester);
      router.go(_album, extra: 'kept');
      await tester.pumpAndSettle();
      openChatPage(router);
      await tester.pumpAndSettle();
      c.read(chatHostProvider).openSettings('/settings/ai');
      await tester.pumpAndSettle();
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(routerTopPath(router), '/chat');
      expect(c.read(chatReturnProvider), isNull);

      await tester.tap(byIconButton('Close chat'));
      await tester.pumpAndSettle();
      expect(routerTopPath(router), _album);
      expect(GoRouterState.of(tester.element(_ground)).extra, 'kept');
      expect(pathInStack(router, _songs), isTrue);
      // The page can be swiped away, to the list below it.
      await _swipe(tester);
      expect(routerTopPath(router), _songs);
      expect(tester.takeException(), isNull);
    },
    variant: _phones,
  );

  testWidgets('a library page below the chat keeps leaving to its list', (
    tester,
  ) async {
    final (c, router) = await _open(tester);
    router.go(_album);
    await tester.pumpAndSettle();
    openChatPage(router);
    await tester.pumpAndSettle();
    c.read(chatHostProvider).openSettings('/settings/ai');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(byIconButton('Close chat'));
    await tester.pumpAndSettle();
    // Back from the detail ends on the library list, as before.
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(routerTopPath(router), _songs);
  }, variant: _phones);

  group('expanded selection panel', () {
    testWidgets('takes Back, so a swipe does not leave the page', (
      tester,
    ) async {
      final (c, router) = await _open(tester);
      router.go(_songs);
      await tester.pumpAndSettle();
      unawaited(router.push<void>(_album));
      await tester.pumpAndSettle();
      c.read(librarySelectionProvider.notifier)
        ..toggle(const TrackId(1))
        ..setExpanded(true);
      // Before the summary lookup prunes the ids the test database lacks.
      await tester.pump();
      expect(c.read(librarySelectionProvider).expanded, isTrue);
      await _swipe(tester);
      expect(routerTopPath(router), _album);
      expect(_ground, findsOneWidget);
      c.read(librarySelectionProvider.notifier).setExpanded(false);
      await tester.pumpAndSettle();
      await _swipe(tester);
      expect(routerTopPath(router), _songs);
      expect(tester.takeException(), isNull);
    }, variant: _phones);
    testWidgets('also takes Back at tablet width (desktop shell)', (
      tester,
    ) async {
      final (c, router) = await _open(tester, width: 1300);
      router.go(_songs);
      await tester.pumpAndSettle();
      unawaited(router.push<void>(_album));
      await tester.pumpAndSettle();
      final edge = tester.getTopLeft(_ground).dx;
      c.read(librarySelectionProvider.notifier)
        ..toggle(const TrackId(1))
        ..setExpanded(true);
      await tester.pump();
      expect(c.read(librarySelectionProvider).expanded, isTrue);
      await _swipe(tester, from: edge + 30);
      expect(routerTopPath(router), _album);
      c.read(librarySelectionProvider.notifier).setExpanded(false);
      await tester.pumpAndSettle();
      await _swipe(tester, from: edge + 30);
      expect(routerTopPath(router), _songs);
      expect(tester.takeException(), isNull);
    }, variant: _phones);
  });

  group('the shell around the page changes', () {
    testWidgets('window crossing the desktop width while the page is held', (
      tester,
    ) async {
      final (_, router) = await _open(tester);
      router.go(_songs);
      await tester.pumpAndSettle();
      unawaited(router.push<void>(_album));
      await tester.pumpAndSettle();
      final navigator = Navigator.of(tester.element(_ground));
      final g = await tester.startGesture(const Offset(30, 400));
      var clock = 0;
      Future<void> move(double dx) async {
        clock += 100;
        await g.moveBy(Offset(dx, 0), timeStamp: Duration(milliseconds: clock));
        await tester.pump(const Duration(milliseconds: 100));
      }

      for (var i = 0; i < 4; i++) {
        await move(60);
      }
      expect(navigator.userGestureInProgress, isTrue);
      // The app swaps its shells at 1200: the old shell's closure is gone.
      tester.view.physicalSize = const Size(1300, 800);
      await tester.pump();
      await tester.pump();
      await move(20);
      await g.up(timeStamp: Duration(milliseconds: clock));
      await tester.pumpAndSettle();
      expect(navigator.userGestureInProgress, isFalse);
      expect(tester.takeException(), isNull);
    }, variant: _phones);

    testWidgets('a selection left expanded does not stop a swipe in Settings', (
      tester,
    ) async {
      final (c, router) = await _open(tester);
      c.read(librarySelectionProvider.notifier)
        ..toggle(const TrackId(1))
        ..setExpanded(true);
      router.go('/settings/library');
      // Frames only: settling would let the summary lookup prune the ids.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(c.read(librarySelectionProvider).expanded, isTrue);
      expect(_ground, findsOneWidget);
      await _swipe(tester);
      expect(routerTopPath(router), isNot('/settings/library'));
    }, variant: _phones);
  });
}
