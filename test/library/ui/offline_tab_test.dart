import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/ui/chat_header_title.dart';
import 'package:hilody/src/ai/ui/chat_return.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../ai/ui/support/chat_ui_support.dart';
import '../../support/app_harness.dart';
import '../../support/fake_local_copies_ui.dart';
import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

Future<void> _pump(
  WidgetTester tester,
  LocalCopiesUi? ui, {
  double width = 400,
  String location = '/library/songs',
  List<Override> chat = const [],
}) async {
  await pumpHilodyApp(
    tester,
    width: width,
    extensions: [
      ...builtInExtensions,
      if (ui != null) FakeLocalCopiesExtension(ui),
    ],
    overrides: [
      if (ui != null) localCopiesUiProvider.overrideWithValue(ui),
      ...chat,
    ],
  );
  _router(tester).go(location);
  await tester.pumpAndSettle();
}

GoRouter _router(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first));

String _location(WidgetTester tester) =>
    _router(tester).routerDelegate.currentConfiguration.last.matchedLocation;

List<String> _tabs(WidgetTester tester) =>
    tester.widget<KSubTabBar>(find.byType(KSubTabBar)).labels;

Finder _sidebarRow() => find.byWidgetPredicate(
  (w) => w is KNavRow && w.label == 'Offline',
  skipOffstage: false,
);

void main() {
  testWidgets('without an extension there is no Offline tab or sidebar row', (
    tester,
  ) async {
    await _pump(tester, null);
    expect(_tabs(tester), hasLength(6));
    expect(_tabs(tester), isNot(contains('Offline')));
    await unmountApp(tester);
    await _pump(tester, null, width: 1280);
    expect(_sidebarRow(), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('the tab is last, follows available, and a swipe reaches it', (
    tester,
  ) async {
    final available = ValueNotifier(false);
    await _pump(
      tester,
      fakeLocalCopiesUi(available),
      location: '/library/folders',
    );
    expect(_tabs(tester), isNot(contains('Offline')));
    available.value = true;
    await tester.pumpAndSettle();
    expect(_tabs(tester).last, 'Offline');
    await tester.dragFrom(const Offset(350, 400), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(_location(tester), '/library/offline');
    expect(find.text('offline page'), findsOneWidget);

    // Gone while it is the page on screen: the first tab.
    available.value = false;
    await tester.pumpAndSettle();
    expect(_location(tester), '/library/songs');
    expect(_tabs(tester), isNot(contains('Offline')));
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('gone behind another page, it does not pull the user back', (
    tester,
  ) async {
    final available = ValueNotifier(true);
    await _pump(
      tester,
      fakeLocalCopiesUi(available),
      location: '/library/offline',
    );
    _router(tester).go('/');
    await tester.pumpAndSettle();
    available.value = false;
    await tester.pumpAndSettle();
    expect(_location(tester), '/');
    // Going back to it then lands on a tab that exists.
    _router(tester).go('/library/offline');
    await tester.pumpAndSettle();
    expect(_location(tester), '/library/songs');

    // Under a pushed page it stays put too.
    available.value = true;
    await tester.pumpAndSettle();
    _router(tester).go('/library/offline');
    await tester.pumpAndSettle();
    _router(tester).push('/library/albums/x');
    await tester.pumpAndSettle();
    available.value = false;
    await tester.pumpAndSettle();
    expect(_location(tester), '/library/albums/x');
    _router(tester).pop();
    await tester.pumpAndSettle();
    expect(_location(tester), '/library/songs');
    await unmountApp(tester);
  });

  // A hidden page still rebuilds when the window or the theme changes.
  for (final (name, hide, hidden) in [
    (
      'a resize on Home',
      (WidgetTester tester, ValueNotifier<bool> available) async {
        _router(tester).go('/');
        await tester.pumpAndSettle();
        available.value = false;
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(410, 800);
      },
      '/',
    ),
    (
      'a rotation under an album page',
      (WidgetTester tester, ValueNotifier<bool> available) async {
        _router(tester).push('/library/albums/x');
        await tester.pumpAndSettle();
        available.value = false;
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(500, 400);
      },
      '/library/albums/x',
    ),
    (
      'a theme change on Home',
      (WidgetTester tester, ValueNotifier<bool> available) async {
        _router(tester).go('/');
        await tester.pumpAndSettle();
        available.value = false;
        await tester.pumpAndSettle();
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      },
      '/',
    ),
    (
      'the tab going while an album page slides in',
      (WidgetTester tester, ValueNotifier<bool> available) async {
        _router(tester).push('/library/albums/x');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        available.value = false;
      },
      '/library/albums/x',
    ),
  ]) {
    testWidgets('$name does not pull the user back', (tester) async {
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final available = ValueNotifier(true);
      await _pump(
        tester,
        fakeLocalCopiesUi(
          available,
          // Reads the theme, like a real page.
          page: (c) =>
              Text('offline page', style: Theme.of(c).textTheme.bodyLarge),
        ),
        location: '/library/offline',
      );
      await hide(tester, available);
      await tester.pumpAndSettle();
      expect(_location(tester), hidden);

      // Back on the list, it moves on to a tab that exists.
      if (hidden == '/') {
        _router(tester).go('/library/offline');
      } else {
        _router(tester).pop();
      }
      await tester.pumpAndSettle();
      expect(_location(tester), '/library/songs');
      expect(tester.takeException(), isNull);
      await unmountApp(tester);
    });
  }

  for (final last in ['/library/albums', '/library/offline']) {
    testWidgets(
      'desktop Back and Forward pass over the gone list, from $last',
      (tester) async {
        final available = ValueNotifier(true);
        await _pump(
          tester,
          fakeLocalCopiesUi(available),
          width: 1280,
          location: '/library/songs',
        );
        Future<void> go(String location) async {
          _router(tester).go(location);
          await tester.pumpAndSettle();
        }

        Future<void> press(IconData button) async {
          await tester.tap(find.byIcon(button));
          await tester.pumpAndSettle();
        }

        await go('/library/folders');
        await go('/library/offline');
        if (last != '/library/offline') await go(last);
        available.value = false;
        await tester.pumpAndSettle();
        final end = last == '/library/offline' ? '/library/songs' : last;
        expect(_location(tester), end);

        await press(KIcons.back);
        expect(_location(tester), '/library/folders');
        await press(KIcons.back);
        expect(_location(tester), '/library/songs');
        await press(KIcons.forward);
        expect(_location(tester), '/library/folders');
        await press(KIcons.forward);
        expect(_location(tester), end);
        await unmountApp(tester);
      },
    );
  }

  for (final slidingIn in [false, true]) {
    testWidgets(
      'gone ${slidingIn ? 'while the chat slides in' : 'under the chat, then '
                'pulled a little'}, the chat stays; closing it moves on',
      (tester) async {
        final available = ValueNotifier(true);
        await _pump(
          tester,
          fakeLocalCopiesUi(available),
          location: '/library/offline',
          chat: [
            ...chatUiOverrides(session: FakeChatSession()),
            chatHostOverride,
          ],
        );
        final router = _router(tester);
        openChatPage(router);
        if (slidingIn) {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          available.value = false;
          await tester.pumpAndSettle();
        } else {
          await tester.pumpAndSettle();
          available.value = false;
          await tester.pumpAndSettle();
        }
        expect(chatPageOnTop(router), isTrue);
        final top = find.byType(ChatHeaderTitle);
        var finger = await tester.startGesture(tester.getCenter(top));
        await finger.moveBy(const Offset(0, 60));
        await tester.pump();
        await tester.pump();
        expect(chatPageOnTop(router), isTrue);
        await finger.up();
        await tester.pumpAndSettle();
        expect(chatPageOnTop(router), isTrue);

        // Dragged away: the list below is on top again and moves on.
        finger = await tester.startGesture(tester.getCenter(top));
        await finger.moveBy(const Offset(0, 600));
        await tester.pump();
        await finger.up();
        await tester.pumpAndSettle();
        expect(_location(tester), '/library/songs');
        expect(tester.takeException(), isNull);
        await unmountApp(tester);
      },
    );
  }

  testWidgets('desktop Back once leaves an album the gone list stood between', (
    tester,
  ) async {
    final available = ValueNotifier(true);
    await _pump(
      tester,
      fakeLocalCopiesUi(available),
      width: 1280,
      location: '/library/folders',
    );
    for (final location in [
      '/library/albums',
      '/library/offline',
      '/library/albums',
    ]) {
      _router(tester).go(location);
      await tester.pumpAndSettle();
    }
    available.value = false;
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(KIcons.back));
    await tester.pumpAndSettle();
    expect(_location(tester), '/library/folders');
    await unmountApp(tester);
  });

  testWidgets('the sidebar row follows available on desktop', (tester) async {
    final available = ValueNotifier(false);
    await _pump(tester, fakeLocalCopiesUi(available), width: 1280);
    expect(_sidebarRow(), findsNothing);
    available.value = true;
    await tester.pumpAndSettle();
    expect(_sidebarRow(), findsOneWidget);
    available.value = false;
    await tester.pumpAndSettle();
    expect(_sidebarRow(), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('a list keeps its scroll position while the tab comes and goes', (
    tester,
  ) async {
    final available = ValueNotifier(false);
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      overrides: [
        localCopiesUiProvider.overrideWithValue(fakeLocalCopiesUi(available)),
      ],
    );
    for (var i = 0; i < 40; i++) {
      await addLibraryTrack(h.db, source: h.sourceId, locator: 'Song $i');
    }
    await h.settle(tester);
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        )
        .position;
    position().jumpTo(300);
    await tester.pump();
    available.value = true;
    await tester.pump();
    await tester.pump();
    expect(_tabs(tester).last, 'Offline');
    expect(position().pixels, 300);
    available.value = false;
    await tester.pump();
    await tester.pump();
    expect(position().pixels, 300);
    await unmountApp(tester);
  });

  testWidgets('a page that throws leaves the frame', (tester) async {
    await _pump(
      tester,
      fakeLocalCopiesUi(
        ValueNotifier(true),
        page: (_) => throw StateError('boom'),
      ),
      location: '/library/offline',
    );
    expect(tester.takeException(), isNull);
    expect(_tabs(tester).last, 'Offline');
    await unmountApp(tester);
  });

  testWidgets('an available that throws or is disposed shows no tab', (
    tester,
  ) async {
    for (final available in <ValueListenable<bool>>[
      BrokenAvailable(),
      ValueNotifier(true)..dispose(),
    ]) {
      await _pump(tester, fakeLocalCopiesUi(available));
      expect(tester.takeException(), isNull);
      expect(_tabs(tester), hasLength(6));
      await unmountApp(tester);
    }
  });

  testWidgets('the Offline list is a list to the chat return', (tester) async {
    await _pump(tester, fakeLocalCopiesUi(ValueNotifier(true)));
    expect(isLibraryDetail('/library/offline'), isFalse);
    expect(isLibraryDetail('/library/albums/x'), isTrue);
    await unmountApp(tester);
  });
}
