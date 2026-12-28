import 'package:flutter/rendering.dart' show RenderViewport;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/shell/ui/dock_fold.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/app_harness.dart';
import '../support/bottom_bar_finders.dart';
import 'support/wide_dock_support.dart';

/// The bar and the gap under it.
const double _drop = KLayout.bottomBar + 8;

KDockFold _dock(WidgetTester tester) => tester
    .element(find.byType(MobileDock))
    .getInheritedWidgetOfExactType<KDockFold>()!;

bool _folded(WidgetTester tester) => _dock(tester).folded;

ScrollPosition _position(WidgetTester tester) =>
    pageState(tester).scroll.position;

/// A finger on the page. The list is alone there, so every `moveBy` scrolls
/// by all of it.
Future<TestGesture> _finger(WidgetTester tester) =>
    tester.startGesture(const Offset(200, 300));

Future<void> _move(WidgetTester tester, TestGesture finger, double dy) async {
  await finger.moveBy(Offset(0, dy));
  await tester.pump();
}

/// One scroll of [dy] by the user; positive goes down the page.
Future<void> _scroll(WidgetTester tester, double dy) async {
  final gesture = await _finger(tester);
  await gesture.moveBy(Offset(0, -dy));
  await gesture.up();
  await tester.pumpAndSettle();
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  double width = 400,
}) async {
  setView(tester, Size(width, 800));
  return pumpStatefulShell(tester, width: width, height: 800);
}

/// A dock over a long page, told by hand that something on it waits.
Future<ValueNotifier<bool>> _pumpCalled(WidgetTester tester) async {
  setView(tester, const Size(400, 800));
  final calls = ValueNotifier(false);
  addTearDown(calls.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ValueListenableBuilder(
        valueListenable: calls,
        builder: (_, called, _) => DockFold(
          enabled: true,
          distance: _drop,
          page: 0,
          calls: called,
          onFold: () {},
          child: DockFoldScrolls(
            child: Scaffold(
              body: ListView(children: const [SizedBox(height: 3000)]),
            ),
          ),
        ),
      ),
    ),
  );
  return calls;
}

KDockFold _called(WidgetTester tester) => tester
    .element(find.byType(DockFoldScrolls))
    .getInheritedWidgetOfExactType<KDockFold>()!;

void _features(WidgetTester tester, FakeAccessibilityFeatures features) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = features;
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

void main() {
  testWidgets('something waiting on a folded dock brings it back, once', (
    tester,
  ) async {
    final calls = await _pumpCalled(tester);
    await _scroll(tester, 40);
    expect(_called(tester).folded, isTrue);
    calls.value = true;
    await tester.pumpAndSettle();
    expect(_called(tester).folded, isFalse);
    expect(_called(tester).progress.value, 0);

    // Still waiting: the next drag folds it again.
    await _scroll(tester, 40);
    expect(_called(tester).folded, isTrue);
    // Built again while it still waits: that is no new call.
    tester
        .element(
          find
              .ancestor(
                of: find.byType(DockFold),
                matching: find.byType(ValueListenableBuilder<bool>),
              )
              .first,
        )
        .markNeedsBuild();
    await tester.pumpAndSettle();
    expect(_called(tester).folded, isTrue);
  });

  testWidgets('under a dragging finger it comes back at once and stays for '
      'that drag and its fling', (tester) async {
    final calls = await _pumpCalled(tester);
    final finger = await _finger(tester);
    var time = Duration.zero;
    Future<void> drag() async {
      for (var i = 0; i < 3; i++) {
        time += const Duration(milliseconds: 10);
        await finger.moveBy(const Offset(0, -20), timeStamp: time);
      }
      await tester.pump();
    }

    await drag();
    expect(_called(tester).folded, isTrue);
    calls.value = true;
    await tester.pump();
    expect(_called(tester).folded, isFalse);
    await drag();
    expect(_called(tester).folded, isFalse);

    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    await finger.up(timeStamp: time);
    final at = position.pixels;
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(at + 24));
    expect(_called(tester).folded, isFalse);

    await _scroll(tester, 60);
    expect(_called(tester).folded, isTrue);
  });

  testWidgets('with animations off it is back at once', (tester) async {
    _features(tester, const FakeAccessibilityFeatures(disableAnimations: true));
    final calls = await _pumpCalled(tester);
    await _scroll(tester, 40);
    expect(_called(tester).progress.value, 1);
    calls.value = true;
    await tester.pump();
    expect(_called(tester).progress.value, 0);
  });

  testWidgets('folds past 24 down, returns past 16 up, a turn counts anew', (
    tester,
  ) async {
    await _pump(tester);
    final finger = await _finger(tester);
    await _move(tester, finger, -24);
    expect(_folded(tester), isFalse);
    await _move(tester, finger, -1);
    expect(_folded(tester), isTrue);
    await _move(tester, finger, 16);
    expect(_folded(tester), isTrue);
    await _move(tester, finger, 1);
    expect(_folded(tester), isFalse);
    await _move(tester, finger, -20);
    await _move(tester, finger, 1);
    await _move(tester, finger, -20);
    expect(_folded(tester), isFalse);
    await finger.up();
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  testWidgets('only the user folds it: the app\'s own scrolls do not', (
    tester,
  ) async {
    await _pump(tester);
    _position(tester).jumpTo(300);
    await tester.pumpAndSettle();
    expect(_folded(tester), isFalse);
    _position(tester).animateTo(
      600,
      duration: const Duration(milliseconds: 200),
      curve: Curves.linear,
    );
    await tester.pumpAndSettle();
    expect(_folded(tester), isFalse);
    await unmountApp(tester);
  });

  testWidgets('whole near the top and near the end; no fold without room to '
      'spare', (tester) async {
    await _pump(tester);
    await _scroll(tester, 40);
    expect(_folded(tester), isTrue);
    _position(tester).jumpTo(12);
    await _scroll(tester, -5);
    expect(_folded(tester), isFalse, reason: 'top');

    final end = _position(tester).maxScrollExtent;
    _position(tester).jumpTo(end - 120);
    await _scroll(tester, 40);
    expect(_folded(tester), isFalse, reason: '80 left of the 108 needed');

    _position(tester).jumpTo(end - 150);
    await _scroll(tester, 40);
    expect(_folded(tester), isTrue);
    await _scroll(tester, 60);
    expect(_folded(tester), isFalse, reason: '50 left of the 68 freed');
    await unmountApp(tester);
  });

  testWidgets('a page left with nothing to scroll gets the whole dock back', (
    tester,
  ) async {
    await _pump(tester);
    await _scroll(tester, 40);
    expect(_folded(tester), isTrue);
    tester.view.physicalSize = const Size(400, 4000);
    await tester.pumpAndSettle();
    expect(_folded(tester), isFalse);
    await unmountApp(tester);
  });

  testWidgets('another tab brings it back, and the count starts over', (
    tester,
  ) async {
    final c = await _pump(tester);
    await _scroll(tester, 40);
    expect(_folded(tester), isTrue);
    c.read(routerProvider).go('/beta');
    await tester.pumpAndSettle();
    expect(_folded(tester), isFalse);
    c.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    await _scroll(tester, 5);
    expect(_folded(tester), isFalse);
    await unmountApp(tester);
  });

  testWidgets('a pushed page and the way back both find it whole', (
    tester,
  ) async {
    final c = await pumpHilodyApp(
      tester,
      width: 400,
      height: 640,
      overrides: [hasCurrentTrackProvider.overrideWith((ref) => true)],
    );
    final router = c.read(routerProvider);
    router.go('/settings');
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(200, 300), const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(_folded(tester), isTrue);

    router.push('/settings/about');
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(_folded(tester), isFalse);
    expect(bottomBar().hitTestable(), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('nothing moves in the page: same padding, same offset, no '
      'rebuild, same dock height', (tester) async {
    await _pump(tester);
    final page = pageState(tester);
    final inset = page.bottomInset;
    final height = tester.getSize(find.byType(MobileDock));
    final builds = page.builds;
    final mini = tester.getRect(find.byType(MiniPlayer));
    final bar = tester.getRect(bottomBar());

    await _scroll(tester, 40);
    expect(tester.getRect(find.byType(MiniPlayer)), mini.shift(_down));
    expect(tester.getRect(bottomBar()), bar.shift(_down));
    expect(_position(tester).pixels, 40);
    expect(page.bottomInset, inset);
    expect(page.builds, builds);
    expect(tester.getSize(find.byType(MobileDock)), height);

    await _scroll(tester, -20);
    expect(tester.getRect(find.byType(MiniPlayer)), mini);
    expect(tester.getRect(bottomBar()), bar);
    expect(_position(tester).pixels, 20);
    await unmountApp(tester);
  });

  testWidgets('with songs picked, the dock keeps its height on every frame of '
      'the way back', (tester) async {
    final c = await _pump(tester);
    c.read(librarySelectionProvider.notifier).addRange(await addThreeSongs(c));
    await tester.pumpAndSettle();
    final page = pageState(tester);
    final height = tester.getSize(find.byType(MobileDock));
    await _scroll(tester, 100);
    expect(_folded(tester), isTrue);
    expect(tester.getSize(find.byType(MobileDock)), height);
    final builds = page.builds;

    final finger = await _finger(tester);
    await _move(tester, finger, 30);
    expect(_folded(tester), isFalse);
    while (tester.binding.hasScheduledFrame) {
      expect(tester.getSize(find.byType(MobileDock)), height);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(MobileDock)), height);
    expect(page.builds, builds);
    await unmountApp(tester);
  });

  testWidgets('a hidden tab whose rows change leaves the dock folded', (
    tester,
  ) async {
    final c = await _pump(tester);
    c.read(routerProvider).go('/beta');
    await tester.pumpAndSettle();
    final hidden = pageState(tester)..setRows(1);
    await tester.pumpAndSettle();
    c.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    await _scroll(tester, 100);
    expect(_folded(tester), isTrue);

    hidden.setRows(60);
    await tester.pumpAndSettle();
    expect(_folded(tester), isTrue);
    hidden.setRows(10);
    await tester.pumpAndSettle();
    expect(_folded(tester), isTrue);
    await unmountApp(tester);
  });

  testWidgets('the bar that left takes no focus or screen reader, and the '
      'room above the mini player takes the page\'s touches', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    bool focusable() => FocusManager.instance.rootScope.descendants.any(
      (n) =>
          n.canRequestFocus &&
          n.context != null &&
          find
              .descendant(
                of: bottomBar(),
                matching: find.byElementPredicate((e) => e == n.context),
              )
              .evaluate()
              .isNotEmpty,
    );
    bool onPage(Offset at) =>
        tester.hitTestOnBinding(at).path.any((e) => e.target is RenderViewport);
    final spot =
        tester.getRect(find.byType(MiniPlayer)).topCenter + const Offset(0, 10);
    expect(focusable(), isTrue);
    expect(find.semantics.byLabel(RegExp('Beta')), findsOne);
    expect(onPage(spot), isFalse);

    await _scroll(tester, 40);
    expect(focusable(), isFalse);
    expect(find.semantics.byLabel(RegExp('Beta')), findsNothing);
    expect(onPage(spot), isTrue);
    semantics.dispose();
    await unmountApp(tester);
  });

  testWidgets('the bar takes no tap while it is leaving', (tester) async {
    final c = await _pump(tester);
    final beta = tester.getCenter(bottomBarButton('Beta'));
    final finger = await _finger(tester);
    await _move(tester, finger, -40);
    await tester.tapAt(beta);
    await finger.up();
    await tester.pumpAndSettle();
    expect(
      c.read(routerProvider).routerDelegate.currentConfiguration.uri.path,
      '/',
    );
    await unmountApp(tester);
  });

  testWidgets('wide: no bar, nothing folds', (tester) async {
    await _pump(tester, width: 700);
    final mini = tester.getRect(find.byType(MiniPlayer));
    await _scroll(tester, 80);
    expect(_folded(tester), isFalse);
    expect(tester.getRect(find.byType(MiniPlayer)), mini);
    await unmountApp(tester);
  });

  testWidgets('with a screen reader on, nothing folds', (tester) async {
    _features(
      tester,
      const FakeAccessibilityFeatures(accessibleNavigation: true),
    );
    await _pump(tester);
    await _scroll(tester, 80);
    expect(_folded(tester), isFalse);
    await unmountApp(tester);
  });

  testWidgets('reduced motion: folded at once', (tester) async {
    _features(tester, const FakeAccessibilityFeatures(disableAnimations: true));
    await _pump(tester);
    final bar = tester.getRect(bottomBar());
    final finger = await _finger(tester);
    await finger.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(tester.getRect(bottomBar()), bar.shift(_down));
    await finger.up();
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  testWidgets('the selection becomes a thin line: list closed, four controls, '
      'a tap on the count brings the dock back', (tester) async {
    final c = await _pump(tester);
    final selection = c.read(librarySelectionProvider.notifier);
    selection.addRange(await addThreeSongs(c));
    selection.setExpanded(true);
    await tester.pumpAndSettle();
    final buttons = find.descendant(
      of: find.byType(KSelectionPanel),
      matching: find.byType(KIconButton),
    );

    await _scroll(tester, 40);
    expect(c.read(librarySelectionProvider).expanded, isFalse);
    expect(
      [for (final b in tester.widgetList<KIconButton>(buttons)) b.icon],
      [KIcons.cancel, KIcons.playCircle, KIcons.moreVert],
    );
    final panel = tester.getRect(find.byType(KSelectionPanel));
    expect(panel.height, 44);
    expect(
      tester.getRect(find.byType(MiniPlayer)).top - panel.bottom,
      8,
      reason: 'it rides on the dropped mini player',
    );

    await tester.tap(find.text('3 songs'));
    await tester.pumpAndSettle();
    expect(_folded(tester), isFalse);
    expect(buttons, findsNWidgets(7));
    expect(tester.getSize(find.byType(KSelectionPanel)).height, 56);
    await unmountApp(tester);
  });

  testWidgets('brought back while a fling runs, the dock stays until the next '
      'drag', (tester) async {
    final c = await _pump(tester);
    c.read(librarySelectionProvider.notifier).addRange(await addThreeSongs(c));
    await tester.pumpAndSettle();
    await tester.fling(find.byType(ListView), const Offset(0, -100), 1500);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_folded(tester), isTrue);

    _dock(tester).unfold();
    final at = _position(tester).pixels;
    await tester.pumpAndSettle();
    expect(_position(tester).pixels, greaterThan(at + 24));
    expect(_folded(tester), isFalse);

    await _scroll(tester, 60);
    expect(_folded(tester), isTrue);
    await unmountApp(tester);
  });

  testWidgets('another tab while a fling runs: the dock does not fold again', (
    tester,
  ) async {
    final c = await _pump(tester);
    await tester.fling(find.byType(ListView), const Offset(0, -100), 1500);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_folded(tester), isTrue);
    c.read(routerProvider).go('/beta');
    await tester.pumpAndSettle();
    expect(_folded(tester), isFalse);
    c.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    expect(_folded(tester), isFalse);
    await unmountApp(tester);
  });

  group('a finger on the dock while the list coasts', () {
    /// A real fling of the list; positive goes down the page.
    Future<void> fling(WidgetTester tester, double dy) async {
      await tester.fling(find.byType(ListView), Offset(0, -dy), 1500);
      // The first frame only starts the clock of the fling.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_position(tester).isScrollingNotifier.value, isTrue);
    }

    Future<void> expectStopped(WidgetTester tester) async {
      final at = _position(tester).pixels;
      await tester.pumpAndSettle();
      expect(_position(tester).pixels, at);
    }

    bool open(ProviderContainer c) => c.read(nowPlayingPanelProvider).open;

    /// The body of the mini player, away from its buttons.
    Offset body(WidgetTester tester) =>
        tester.getRect(find.byType(MiniPlayer)).centerLeft +
        const Offset(90, 0);

    testWidgets('stops it at once and brings the whole dock back; the tap '
        'does its work', (tester) async {
      final c = await _pump(tester);
      await fling(tester, 100);
      expect(_folded(tester), isTrue);

      final finger = await tester.startGesture(body(tester));
      await tester.pump();
      expect(_folded(tester), isFalse);
      expect(_position(tester).isScrollingNotifier.value, isFalse);
      final at = _position(tester).pixels;
      // Short of a long press, which would open the queue.
      await tester.pump(const Duration(milliseconds: 200));
      expect(_position(tester).pixels, at);
      await finger.up();
      await tester.pumpAndSettle();
      expect(open(c), isTrue);
      await unmountApp(tester);
    });

    testWidgets('the menu of the selection line opens', (tester) async {
      final c = await _pump(tester);
      c
          .read(librarySelectionProvider.notifier)
          .addRange(await addThreeSongs(c));
      await tester.pumpAndSettle();
      await fling(tester, 100);
      final finger = await tester.startGesture(
        tester.getCenter(find.byIcon(KIcons.moreVert)),
      );
      // A real finger stays down for some frames: the line grows under it.
      await tester.pump(const Duration(milliseconds: 80));
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await unmountApp(tester);
    });

    testWidgets('the count of the selection: the dock stays back', (
      tester,
    ) async {
      final c = await _pump(tester);
      c
          .read(librarySelectionProvider.notifier)
          .addRange(await addThreeSongs(c));
      await tester.pumpAndSettle();
      await fling(tester, 100);
      await tester.tap(find.text('3 songs'));
      await expectStopped(tester);
      expect(_folded(tester), isFalse);
      await unmountApp(tester);
    });

    testWidgets('a whole dock stops it too', (tester) async {
      final c = await _pump(tester);
      _position(tester).jumpTo(1500);
      await tester.pumpAndSettle();
      await fling(tester, -100);
      expect(_folded(tester), isFalse);
      await tester.tapAt(body(tester));
      await tester.pump();
      expect(_position(tester).isScrollingNotifier.value, isFalse);
      await tester.pumpAndSettle();
      expect(open(c), isTrue);
      await unmountApp(tester);
    });

    testWidgets('a list at rest is left as it is: the dock stays folded', (
      tester,
    ) async {
      await _pump(tester);
      await _scroll(tester, 40);
      final finger = await tester.startGesture(body(tester));
      expect(_folded(tester), isTrue);
      await finger.cancel();
      await tester.pumpAndSettle();
      await unmountApp(tester);
    });

    testWidgets('a list that left the screen while coasting does not count', (
      tester,
    ) async {
      final c = await _pump(tester);
      // Fast enough to outlast the page transition.
      await tester.fling(find.byType(ListView), const Offset(0, -100), 5000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final under = _position(tester);
      c.read(routerProvider).push('/child');
      // The page under it coasts on while this one comes in.
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(under.isScrollingNotifier.value, isTrue, reason: 'covered');
      await _scroll(tester, 40);
      expect(_folded(tester), isTrue);
      final finger = await tester.startGesture(body(tester));
      await tester.pump();
      expect(_folded(tester), isTrue);
      await finger.cancel();
      await tester.pumpAndSettle();
      await unmountApp(tester);
    });

    testWidgets('a drag of the mini player still runs', (tester) async {
      final c = await _pump(tester);
      await fling(tester, 100);
      await tester.dragFrom(body(tester), const Offset(0, -500));
      expect(_position(tester).isScrollingNotifier.value, isFalse);
      await tester.pumpAndSettle();
      expect(open(c), isTrue);
      await unmountApp(tester);
    });
  });

  testWidgets('Now Playing opens and closes over a folded dock', (
    tester,
  ) async {
    final c = await _pump(tester);
    await _scroll(tester, 40);
    final mini = tester.getRect(find.byType(MiniPlayer));
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();
    expect(c.read(nowPlayingPanelProvider).open, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_folded(tester), isTrue);
    expect(tester.getRect(find.byType(MiniPlayer)), mini);
    await unmountApp(tester);
  });
}

const _down = Offset(0, _drop);
