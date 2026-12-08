import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/state/browse/selection_providers.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/shell/ui/mobile_dock.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/bottom_bar_finders.dart';
import 'support/wide_dock_support.dart';

Rect _mini(WidgetTester tester) => tester.getRect(find.byType(MiniPlayer));

void main() {
  testWidgets('rotating an iPhone: the bar goes and comes back with the '
      'same tab, page state, scroll offset and mini player', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      setView(tester, const Size(393, 852), top: 59, bottom: 34);
      final c = await pumpStatefulShell(tester);
      c.read(routerProvider).go('/beta');
      await tester.pumpAndSettle();
      expect(bottomBarSelectedLabel(tester), 'Beta');
      await tester.tap(find.text('B count 0'));
      await tester.pump();
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      final offset = pageState(tester).scroll.offset;
      expect(offset, greaterThan(0));
      expect(pageState(tester).count, 1);
      final page = tester.element(find.byType(StatefulPage));
      final mini = tester.element(find.byType(MiniPlayer));
      expect(bottomBar(), findsOneWidget);
      expect(_mini(tester).left, 16);
      expect(_mini(tester).right, 393 - 16);

      // Landscape: 852 x 393, insets left / right 59, bottom 21.
      setView(tester, const Size(852, 393), left: 59, right: 59, bottom: 21);
      await tester.pumpAndSettle();
      expect(bottomBar(), findsNothing);
      expect(_mini(tester).left, 59 + 16);
      expect(_mini(tester).right, 852 - 59 - 16);
      expect(_mini(tester).height, 72);
      // iOS: the home indicator's inset is capped at 20 under the last block.
      expect(393 - 20 - _mini(tester).bottom, 0);
      expect(tester.element(find.byType(StatefulPage)), same(page));
      expect(tester.element(find.byType(MiniPlayer)), same(mini));
      expect(pageState(tester).count, 1);
      expect(pageState(tester).scroll.offset, offset);

      // Back to portrait.
      setView(tester, const Size(393, 852), top: 59, bottom: 34);
      await tester.pumpAndSettle();
      expect(bottomBar(), findsOneWidget);
      expect(bottomBarSelectedLabel(tester), 'Beta');
      expect(tester.element(find.byType(StatefulPage)), same(page));
      expect(tester.element(find.byType(MiniPlayer)), same(mini));
      expect(pageState(tester).count, 1);
      expect(pageState(tester).scroll.offset, offset);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  group('the limit is 600 wide after the side insets', () {
    for (final (width, left, right, bar) in [
      (599.0, 0.0, 0.0, true),
      (600.0, 0.0, 0.0, false),
      (1199.0, 0.0, 0.0, false),
      (694.0, 47.0, 48.0, true),
      (695.0, 47.0, 48.0, false),
    ]) {
      testWidgets('$width wide, insets $left / $right: '
          '${bar ? 'bar' : 'no bar'}', (tester) async {
        setView(tester, Size(width, 700), left: left, right: right);
        await pumpStatefulShell(tester, width: width, height: 700);
        expect(bottomBar(), bar ? findsOneWidget : findsNothing);
        expect(_mini(tester).left, left + 16);
        expect(_mini(tester).right, width - right - 16);
      });
    }
  });

  group('wide, no song', () {
    for (final inset in [24.0, 48.0]) {
      testWidgets('no dock: the page keeps the system inset $inset', (
        tester,
      ) async {
        setView(tester, const Size(800, 600), bottom: inset);
        await pumpStatefulShell(tester, width: 800, height: 600, song: false);
        expect(find.byType(MobileDock), findsNothing);
        expect(bottomBar(), findsNothing);
        expect(pageState(tester).bottomInset, inset);
      });
    }

    testWidgets('a song coming and going keeps the page '
        'state and scroll offset', (tester) async {
      setView(tester, const Size(800, 600), bottom: 24);
      final c = await pumpStatefulShell(
        tester,
        width: 800,
        height: 600,
        song: false,
      );
      await tester.tap(find.text('A count 0'));
      await tester.pump();
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      final offset = pageState(tester).scroll.offset;
      final page = tester.element(find.byType(StatefulPage));
      void expectKept() {
        expect(tester.element(find.byType(StatefulPage)), same(page));
        expect(pageState(tester).count, 1);
        expect(pageState(tester).scroll.offset, offset);
      }

      c.read(songFlagProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(bottomBar(), findsNothing);
      expect(pageState(tester).bottomInset, 24 + MiniPlayer.height);
      expectKept();

      c.read(songFlagProvider.notifier).set(false);
      await tester.pumpAndSettle();
      expect(find.byType(MobileDock), findsNothing);
      expect(pageState(tester).bottomInset, 24);
      expectKept();
    });
  });

  for (final width in [393.0, 800.0]) {
    testWidgets('a selection starting and ending keeps the mini player\'s '
        'state, $width wide', (tester) async {
      setView(tester, Size(width, 852), bottom: 24);
      final c = await pumpStatefulShell(tester, width: width, height: 852);
      final mini = tester.element(find.byType(MiniPlayer));
      final selection = c.read(librarySelectionProvider.notifier);
      selection.addRange(await addThreeSongs(c));
      await tester.pumpAndSettle();
      expect(find.byType(KSelectionPanel), findsOneWidget);
      expect(tester.element(find.byType(MiniPlayer)), same(mini));
      selection.clear();
      await tester.pumpAndSettle();
      expect(find.byType(KSelectionPanel), findsNothing);
      expect(tester.element(find.byType(MiniPlayer)), same(mini));
      await unmountApp(tester);
    });
  }

  group('SnackBar and keyboard, wide', () {
    Rect snackSurface(WidgetTester tester) => tester.getRect(
      find
          .descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Material),
          )
          .first,
    );

    Future<void> showSnack(WidgetTester tester) async {
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .showSnackBar(const SnackBar(content: Text('hello')));
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('8 above the mini player', (tester) async {
      setView(tester, const Size(800, 600), bottom: 24);
      await pumpStatefulShell(tester, width: 800, height: 600);
      await showSnack(tester);
      expect(_mini(tester).top - snackSurface(tester).bottom, closeTo(8, 0.01));
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('with no dock: 8 above the system inset', (tester) async {
      setView(tester, const Size(800, 600), bottom: 24);
      await pumpStatefulShell(tester, width: 800, height: 600, song: false);
      await showSnack(tester);
      expect(600 - 24 - snackSurface(tester).bottom, closeTo(8, 0.01));
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('keyboard open: the dock takes no room', (tester) async {
      setView(tester, const Size(800, 600), bottom: 24);
      await pumpStatefulShell(tester, width: 800, height: 600);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(() => tester.view.viewInsets = FakeViewPadding.zero);
      await tester.pumpAndSettle();
      expect(find.byType(MiniPlayer), findsNothing);
      expect(find.byType(MiniPlayer, skipOffstage: false), findsOneWidget);
      expect(pageState(tester).bottomInset, 0);
    });
  });
}
