import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/back_swipe_app.dart';
import 'support/host.dart';

final _both = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

const _bleed = EdgeInsets.symmetric(horizontal: 59);
const _landscape = Size(852, 393);

/// Two tabs, each with its own navigator and a sub-page, under a host.
class _Tabs {
  final index = ValueNotifier(0);
  final keys = [GlobalKey<NavigatorState>(), GlobalKey<NavigatorState>()];
  static const pages = [ValueKey('tab-0-page'), ValueKey('tab-1-page')];

  Widget get widget => MaterialApp(
    theme: buildKanaruTheme(brightness: Brightness.light),
    builder: (context, _) => KPageBleed(
      insets: _bleed,
      child: KBackSwipeHost(
        canSwipe: () => true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 59),
          child: ValueListenableBuilder<int>(
            valueListenable: index,
            // As the shell's branches: hidden ones are offstage with muted
            // tickers.
            builder: (context, i, _) => Stack(
              fit: StackFit.passthrough,
              children: [
                for (var t = 0; t < 2; t++)
                  Offstage(
                    offstage: t != i,
                    child: TickerMode(
                      enabled: t == i,
                      child: HeroControllerScope.none(
                        child: Navigator(
                          key: keys[t],
                          onGenerateRoute: (_) => MaterialPageRoute<void>(
                            builder: (_) => Text('tab $t home'),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> open(WidgetTester tester) async {
    useWindow(tester, _landscape);
    await tester.pumpWidget(widget);
    for (var t = 0; t < 2; t++) {
      keys[t].currentState!.push(
        KDetailPage(
          key: ValueKey('p$t'),
          child: SizedBox.expand(key: pages[t]),
        ).createRoute(keys[t].currentContext!),
      );
    }
    await tester.pumpAndSettle();
  }

  Finder page(int t) => find.byKey(pages[t], skipOffstage: false);
}

void main() {
  group('cutout strip', () {
    testWidgets('a drag on the strip leaves the page', (tester) async {
      final app = BackSwipeApp(bleed: _bleed, withHost: true);
      await app.open(tester, window: _landscape);
      await flick(tester, 30, 160);
      expect(find.byKey(pageKey), findsNothing);
    }, variant: _both);

    testWidgets('the strip does nothing without the host', (tester) async {
      final app = BackSwipeApp(bleed: _bleed);
      await app.open(tester, window: _landscape);
      await flick(tester, 30, 160);
      expect(find.byKey(pageKey), findsOneWidget);
    }, variant: _both);

    testWidgets('canSwipe false blocks the strip and the zone', (tester) async {
      var allowed = false;
      final app = BackSwipeApp(
        bleed: _bleed,
        withHost: true,
        canSwipe: () => allowed,
      );
      await app.open(tester, window: _landscape);
      await flick(tester, 30, 160);
      await flick(tester, 59 + 30, 160);
      expect(find.byKey(pageKey), findsOneWidget);
      allowed = true;
      await flick(tester, 59 + 30, 160);
      expect(find.byKey(pageKey), findsNothing);
    }, variant: _both);

    testWidgets('canSwipe turned false during the drag: the page stays', (
      tester,
    ) async {
      var allowed = true;
      final app = BackSwipeApp(
        bleed: _bleed,
        withHost: true,
        canSwipe: () => allowed,
      );
      await app.open(tester, window: _landscape);
      final f = await Finger.down(tester, 30, y: 200);
      await f.move(500, steps: 10, ms: 100);
      allowed = false;
      await f.up();
      await tester.pumpAndSettle();
      expect(find.byKey(pageKey), findsOneWidget);
      expect(app.edge(tester), 0);
      expect(app.gestureOpen, isFalse);
    }, variant: _both);

    // A drag that started on the strip never passed the navigator's own
    // pointer listener, so nothing cancels it when the page changes.
    Future<(BackSwipeApp, Finger)> held(WidgetTester tester) async {
      final app = BackSwipeApp(bleed: _bleed, withHost: true);
      await app.open(tester, window: _landscape);
      final f = await Finger.down(tester, 30, y: 200);
      await f.move(300, steps: 6, ms: 100);
      expect(app.gestureOpen, isTrue);
      return (app, f);
    }

    testWidgets('popped by code while held: the pop runs to its end', (
      tester,
    ) async {
      final (app, f) = await held(tester);
      app.navigator.pop();
      await tester.pump();
      await f.move(100, steps: 2, ms: 16);
      await f.up();
      await tester.pumpAndSettle();
      expect(find.byKey(pageKey), findsNothing);
      expect(app.gestureOpen, isFalse);
      expect(tester.takeException(), isNull);
    }, variant: _both);

    testWidgets('removed by code while held: the finger is ignored', (
      tester,
    ) async {
      final (app, f) = await held(tester);
      app.navigator.removeRoute(app.route);
      await tester.pump();
      await f.move(100, steps: 2, ms: 16);
      await f.up();
      await tester.pumpAndSettle();
      expect(find.byKey(pageKey), findsNothing);
      expect(app.gestureOpen, isFalse);
      expect(tester.takeException(), isNull);
    }, variant: _both);

    testWidgets('covered while held: it goes back to rest', (tester) async {
      final (app, f) = await held(tester);
      unawaited(
        app.navigator.push(
          MaterialPageRoute<void>(builder: (_) => const Text('over')),
        ),
      );
      await tester.pump();
      final before = app.edge(tester);
      await f.move(100, steps: 2, ms: 16);
      // The finger no longer steers it: it only goes back.
      expect(app.edge(tester), lessThanOrEqualTo(before));
      await f.up();
      await tester.pumpAndSettle();
      expect(app.gestureOpen, isFalse);
      app.navigator.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(pageKey), findsOneWidget);
      expect(app.edge(tester), 0);
    }, variant: _both);

    testWidgets('an error in canSwipe is reported and the page settles back', (
      tester,
    ) async {
      var throwing = false;
      final app = BackSwipeApp(
        bleed: _bleed,
        withHost: true,
        canSwipe: () {
          if (throwing) throw StateError('shell is gone');
          return true;
        },
      );
      await app.open(tester, window: _landscape);
      final f = await Finger.down(tester, 30, y: 200);
      await f.move(500, steps: 10, ms: 100);
      throwing = true;
      await f.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isA<StateError>());
      expect(find.byKey(pageKey), findsOneWidget);
      expect(app.edge(tester), 0);
      expect(app.gestureOpen, isFalse);
    }, variant: _both);

    testWidgets('a page laid over the edge refuses the strip', (tester) async {
      final app = BackSwipeApp(bleed: _bleed, withHost: true);
      await app.open(tester, window: _landscape);
      app.navigator.push(
        PageRouteBuilder<void>(
          opaque: false,
          pageBuilder: (_, _, _) => const ColoredBox(
            color: Color(0x80000000),
            child: SizedBox.expand(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await flick(tester, 30, 160);
      expect(find.byKey(pageKey), findsOneWidget);
      app.navigator.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(pageKey), findsOneWidget);
    }, variant: _both);
  });

  group('tabs', () {
    testWidgets('the strip leaves the page of the visible tab only', (
      tester,
    ) async {
      final tabs = _Tabs();
      await tabs.open(tester);
      await flick(tester, 30, 160);
      expect(tabs.page(0), findsNothing);
      expect(tabs.page(1), findsOneWidget);
      tabs.index.value = 1;
      await tester.pumpAndSettle();
      expect(find.byKey(_Tabs.pages[1]), findsOneWidget);
      await flick(tester, 30, 160);
      expect(tabs.page(1), findsNothing);
    }, variant: _both);

    testWidgets('a tab hidden while held past half keeps its page', (
      tester,
    ) async {
      final tabs = _Tabs();
      await tabs.open(tester);
      final navigator = tabs.keys[0].currentState!;
      final f = await Finger.down(tester, 59 + 30, y: 200);
      await f.move(500, steps: 10, ms: 100);
      expect(navigator.userGestureInProgress, isTrue);
      tabs.index.value = 1; // another finger taps the dock
      await tester.pump();
      await tester.pump();
      await f.up();
      await tester.pumpAndSettle();
      expect(navigator.userGestureInProgress, isFalse);
      expect(tabs.page(0), findsOneWidget);
      expect(navigator.canPop(), isTrue);
      tabs.index.value = 0;
      await tester.pumpAndSettle();
      expect(find.byKey(_Tabs.pages[0]), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(_Tabs.pages[0])).dx, _bleed.left);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(_Tabs.pages[0]), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: _both);
  });
}
