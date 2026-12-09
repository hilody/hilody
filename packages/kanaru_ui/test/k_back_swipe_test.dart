import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/back_swipe/k_back_swipe_zone.dart';
import 'package:material_ui/material_ui.dart';

import 'support/back_swipe_app.dart';
import 'support/host.dart';

final _both = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

void main() {
  group('zone and release', () {
    testWidgets('from x=47 a slow drag past half leaves the page', (
      tester,
    ) async {
      final app = BackSwipeApp();
      await app.open(tester);
      await slowSwipe(tester, 47, 260);
      expect(find.byKey(pageKey), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(app.gestureOpen, isFalse);
    }, variant: _both);

    testWidgets('from x=49 nothing happens', (tester) async {
      final app = BackSwipeApp();
      await app.open(tester);
      await slowSwipe(tester, 49, 260);
      expect(find.byKey(pageKey), findsOneWidget);
      expect(app.edge(tester), 0);
    }, variant: _both);

    testWidgets('released before half the page returns', (tester) async {
      final app = BackSwipeApp();
      await app.open(tester);
      await slowSwipe(tester, 30, 100);
      expect(app.edge(tester), 0);
      expect(app.gestureOpen, isFalse);
      expect(app.navigator.canPop(), isTrue);
    }, variant: _both);

    testWidgets('a fast fling before half leaves', (tester) async {
      final app = BackSwipeApp();
      await app.open(tester);
      await flick(tester, 30, 80);
      expect(find.byKey(pageKey), findsNothing);
    }, variant: _both);

    testWidgets('a leftward fling after half stays', (tester) async {
      final app = BackSwipeApp();
      await app.open(tester);
      final f = await Finger.down(tester, 30);
      await f.move(260);
      await f.move(-80, steps: 4, ms: 16);
      await f.up();
      await tester.pumpAndSettle();
      expect(app.edge(tester), 0);
      expect(app.gestureOpen, isFalse);
    }, variant: _both);

    testWidgets('a pointer cancel past half stays', (tester) async {
      final app = BackSwipeApp();
      await app.open(tester);
      final f = await Finger.down(tester, 30);
      await f.move(260);
      await f.cancel();
      await tester.pumpAndSettle();
      expect(find.byKey(pageKey), findsOneWidget);
      expect(app.edge(tester), 0);
      expect(app.gestureOpen, isFalse);
    }, variant: _both);

    testWidgets('a second finger is ignored while one holds the page', (
      tester,
    ) async {
      final app = BackSwipeApp();
      await app.open(tester);
      final first = await Finger.down(tester, 30);
      await first.move(100);
      final before = app.edge(tester);
      final second = await Finger.down(tester, 20, y: 600, pointer: 2);
      await second.move(200);
      await first.move(20, steps: 2);
      expect(app.edge(tester) - before, closeTo(20, 1));
      await second.up();
      await first.up();
      await tester.pumpAndSettle();
    }, variant: _both);

    testWidgets('a second finger that goes down before the drag is ignored', (
      tester,
    ) async {
      final app = BackSwipeApp();
      await app.open(tester);
      final first = await Finger.down(tester, 30);
      await first.move(6, steps: 1, ms: 16); // not past the slop yet
      final second = await Finger.down(tester, 20, y: 600, pointer: 2);
      await first.move(40, steps: 2, ms: 16);
      final start = app.edge(tester);
      await second.move(100, steps: 2, ms: 16);
      await first.move(30, steps: 1, ms: 16);
      expect(app.edge(tester) - start, closeTo(30, 1));
      await second.up();
      await first.cancel();
      await tester.pumpAndSettle();
    }, variant: _both);

    testWidgets('a mouse does nothing', (tester) async {
      final app = BackSwipeApp();
      await app.open(tester);
      final f = await Finger.down(tester, 30, kind: PointerDeviceKind.mouse);
      await f.move(260);
      await f.up();
      await tester.pumpAndSettle();
      expect(find.byKey(pageKey), findsOneWidget);
    }, variant: _both);

    testWidgets('Linux has no zone and a drag does nothing', (tester) async {
      final app = BackSwipeApp();
      await app.open(tester);
      expect(find.byType(KBackSwipeZone), findsNothing);
      await slowSwipe(tester, 30, 260);
      expect(find.byKey(pageKey), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });

  group('page follows the finger', () {
    testWidgets('the edge moves with the finger, the page below stays', (
      tester,
    ) async {
      final app = BackSwipeApp();
      await app.open(tester);
      final f = await Finger.down(tester, 30);
      await f.move(40, steps: 2, ms: 16); // past the slop: accepted
      final start = app.edge(tester);
      final homeX = tester.getTopLeft(find.text('home')).dx;
      for (var i = 0; i < 6; i++) {
        await f.move(25, steps: 1, ms: 16);
        expect(app.edge(tester) - start, closeTo(25.0 * (i + 1), 1));
        expect(tester.getTopLeft(find.text('home')).dx, homeX);
      }
      await f.up();
      await tester.pump();
      // No jump when the finger lifts.
      expect(app.edge(tester) - start, closeTo(150, 30));
      await tester.pumpAndSettle();
    }, variant: _both);

    testWidgets('landscape with cutout strips: the edge stays under it', (
      tester,
    ) async {
      final app = BackSwipeApp(
        bleed: const EdgeInsets.symmetric(horizontal: 59),
      );
      await app.open(tester, window: const Size(852, 393));
      final f = await Finger.down(tester, 59 + 30, y: 200);
      await f.move(40, steps: 2, ms: 16);
      final start = app.edge(tester);
      final ground = tester.getRect(find.byKey(KDetailPage.groundKey));
      await f.move(200, steps: 4, ms: 16);
      expect(app.edge(tester) - start, closeTo(200, 1));
      // The tinted ground travels with the page, so no strip of the page
      // below is left on the finger's side.
      expect(
        tester.getRect(find.byKey(KDetailPage.groundKey)).left - ground.left,
        closeTo(200, 1),
      );
      await f.up();
      await tester.pumpAndSettle();
    }, variant: _both);

    testWidgets('a finger-held page is on the slide, also at desktop width', (
      tester,
    ) async {
      final app = BackSwipeApp();
      await app.open(tester, window: const Size(1400, 900));
      final slides = find.ancestor(
        of: find.byKey(pageKey),
        matching: find.byType(SlideTransition),
      );
      expect(slides, findsNothing);
      final f = await Finger.down(tester, 30);
      await f.move(100, steps: 4, ms: 16);
      expect(slides, findsOneWidget);
      expect(app.edge(tester), greaterThan(40));
      await f.up();
      await tester.pumpAndSettle();
      expect(slides, findsNothing);
    }, variant: _both);

    testWidgets('Back after a cancelled swipe uses the normal curve', (
      tester,
    ) async {
      final app = BackSwipeApp();
      await app.open(tester);
      await slowSwipe(tester, 30, 100);
      app.navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      // The ease-in reverse curve is well past a linear mapping (100) after a
      // quarter of the time.
      expect(app.edge(tester), greaterThan(150));
      await tester.pumpAndSettle();
    }, variant: _both);
  });

  group('when the swipe does not apply', () {
    testWidgets('Android inset: x=10 is the system edge, x=30 pops', (
      tester,
    ) async {
      final app = BackSwipeApp(gestureInsets: const EdgeInsets.only(left: 24));
      await app.open(tester);
      await slowSwipe(tester, 10, 260);
      expect(find.byKey(pageKey), findsOneWidget);
      await slowSwipe(tester, 30, 260);
      expect(find.byKey(pageKey), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('Android without an inset pops from x=2', (tester) async {
      final app = BackSwipeApp();
      await app.open(tester);
      await slowSwipe(tester, 2, 260);
      expect(find.byKey(pageKey), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('iOS ignores the inset', (tester) async {
      final app = BackSwipeApp(gestureInsets: const EdgeInsets.only(left: 24));
      await app.open(tester);
      await slowSwipe(tester, 10, 260);
      expect(find.byKey(pageKey), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('the first route has no swipe', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildKanaruTheme(brightness: Brightness.light),
          home: Navigator(
            pages: const [
              KDetailPage(
                key: ValueKey('only'),
                child: SizedBox.expand(key: pageKey),
              ),
            ],
            onDidRemovePage: (_) {},
          ),
        ),
      );
      await slowSwipe(tester, 30, 260);
      expect(find.byKey(pageKey), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(pageKey)).dx, 0);
    }, variant: _both);

    testWidgets('a page that blocks Back has no swipe', (tester) async {
      final app = BackSwipeApp(
        page: const PopScope(
          canPop: false,
          child: SizedBox.expand(key: pageKey),
        ),
      );
      await app.open(tester);
      await slowSwipe(tester, 30, 260);
      expect(find.byKey(pageKey), findsOneWidget);
      expect(app.edge(tester), 0);
    }, variant: _both);

    testWidgets('while the page is still arriving there is no swipe', (
      tester,
    ) async {
      final app = BackSwipeApp();
      await app.open(tester, settle: false);
      final f = await Finger.down(tester, 30);
      await f.move(40, steps: 2, ms: 16);
      expect(app.gestureOpen, isFalse);
      await f.up();
      await tester.pumpAndSettle();
    }, variant: _both);

    testWidgets('Back blocked between the touch and the drag: no swipe', (
      tester,
    ) async {
      final canPop = ValueNotifier(true);
      final app = BackSwipeApp(
        page: ValueListenableBuilder<bool>(
          valueListenable: canPop,
          builder: (_, value, _) => PopScope(
            canPop: value,
            child: const SizedBox.expand(key: pageKey),
          ),
        ),
      );
      await app.open(tester);
      final f = await Finger.down(tester, 30);
      await f.move(6, steps: 1, ms: 16);
      canPop.value = false;
      await tester.pump();
      await f.move(200, steps: 4, ms: 16);
      expect(app.gestureOpen, isFalse);
      expect(app.edge(tester), 0);
      await f.up();
      await tester.pumpAndSettle();
    }, variant: _both);

    testWidgets('Back blocked during the drag: the page stays', (tester) async {
      final canPop = ValueNotifier(true);
      final app = BackSwipeApp(
        page: ValueListenableBuilder<bool>(
          valueListenable: canPop,
          builder: (_, value, _) => PopScope(
            canPop: value,
            child: const SizedBox.expand(key: pageKey),
          ),
        ),
      );
      await app.open(tester);
      final f = await Finger.down(tester, 30);
      await f.move(260);
      canPop.value = false;
      await tester.pump();
      await f.up();
      await tester.pumpAndSettle();
      expect(find.byKey(pageKey), findsOneWidget);
      expect(app.edge(tester), 0);
      expect(app.gestureOpen, isFalse);
    }, variant: _both);
  });
}
