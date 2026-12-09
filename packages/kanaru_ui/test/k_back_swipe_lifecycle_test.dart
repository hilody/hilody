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

/// Pages of one navigator kept by the test; `onPopPage` is the old refusal
/// hook a page-based router uses to answer a pop itself.
class _Pages extends StatefulWidget {
  const _Pages({super.key, required this.removeAfterRefuse});

  final bool removeAfterRefuse;

  @override
  State<_Pages> createState() => _PagesState();
}

class _PagesState extends State<_Pages> {
  var detail = true;
  var extra = false;
  var refused = 0;

  void addExtra() => setState(() => extra = true);

  @override
  Widget build(BuildContext context) => Navigator(
    pages: [
      const MaterialPage<void>(key: ValueKey('home'), child: Text('home')),
      if (detail)
        const KDetailPage(
          key: ValueKey('detail'),
          child: SizedBox.expand(key: pageKey),
        ),
      if (extra)
        const MaterialPage<void>(key: ValueKey('extra'), child: Text('extra')),
    ],
    // ignore: deprecated_member_use
    onPopPage: (route, result) {
      refused++;
      if (widget.removeAfterRefuse) {
        Future.microtask(() => setState(() => detail = false));
      }
      return false;
    },
  );
}

void main() {
  group('the page changes while a finger holds it', () {
    testWidgets('popped by something else: the pop runs, the gesture closes', (
      tester,
    ) async {
      final app = BackSwipeApp();
      await app.open(tester);
      final f = await Finger.down(tester, 30);
      await f.move(150);
      expect(app.gestureOpen, isTrue);
      app.navigator.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(pageKey), findsNothing);
      expect(app.gestureOpen, isFalse);
      await f.move(50, steps: 2);
      await f.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await app.pushPage(tester, const SizedBox.expand(key: pageKey));
      expect(find.byKey(pageKey), findsOneWidget);
    }, variant: _both);

    testWidgets('removed (replaced by a go): no exception, gesture closes', (
      tester,
    ) async {
      final app = BackSwipeApp();
      await app.open(tester);
      final f = await Finger.down(tester, 30);
      await f.move(150);
      app.navigator.removeRoute(app.route);
      await tester.pumpAndSettle();
      expect(app.gestureOpen, isFalse);
      await f.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('home'), findsOneWidget);
    }, variant: _both);

    testWidgets(
      'covered by another page: it returns to rest, next page works',
      (tester) async {
        final app = BackSwipeApp();
        await app.open(tester);
        final f = await Finger.down(tester, 30);
        await f.move(250);
        unawaited(
          app.navigator.push(
            MaterialPageRoute<void>(builder: (_) => const Text('over')),
          ),
        );
        await tester.pumpAndSettle();
        expect(app.gestureOpen, isFalse);
        expect(find.text('over'), findsOneWidget);
        await f.up();
        await tester.pumpAndSettle();
        expect(find.text('over'), findsOneWidget);
        app.navigator.pop();
        await tester.pumpAndSettle();
        expect(find.byKey(pageKey), findsOneWidget);
        expect(app.edge(tester), 0);
      },
      variant: _both,
    );

    testWidgets('covered by a translucent page: it returns to rest', (
      tester,
    ) async {
      final app = BackSwipeApp();
      await app.open(tester);
      final f = await Finger.down(tester, 30);
      await f.move(250);
      unawaited(
        app.navigator.push(
          PageRouteBuilder<void>(
            opaque: false,
            pageBuilder: (_, _, _) => const SizedBox.expand(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(app.gestureOpen, isFalse);
      expect(app.edge(tester), 0);
      await f.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }, variant: _both);

    testWidgets('a page added above by the router: it returns to rest', (
      tester,
    ) async {
      final pages = GlobalKey<_PagesState>();
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildKanaruTheme(brightness: Brightness.light),
          home: _Pages(key: pages, removeAfterRefuse: false),
        ),
      );
      final navigator = Navigator.of(tester.element(find.byKey(pageKey)));
      final f = await Finger.down(tester, 30);
      await f.move(250);
      expect(navigator.userGestureInProgress, isTrue);
      pages.currentState!.addExtra();
      await tester.pumpAndSettle();
      expect(find.text('extra'), findsOneWidget);
      expect(navigator.userGestureInProgress, isFalse);
      await f.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(navigator.userGestureInProgress, isFalse);
    }, variant: _both);

    testWidgets('Back refused after the release: the page returns', (
      tester,
    ) async {
      final pages = GlobalKey<_PagesState>();
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildKanaruTheme(brightness: Brightness.light),
          home: _Pages(key: pages, removeAfterRefuse: false),
        ),
      );
      await slowSwipe(tester, 30, 260);
      expect(pages.currentState!.refused, 1);
      expect(find.byKey(pageKey), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(pageKey)).dx, 0);
      expect(
        Navigator.of(tester.element(find.byKey(pageKey))).userGestureInProgress,
        isFalse,
      );
    }, variant: _both);

    testWidgets('Back refused, then the page is removed: it leaves forward', (
      tester,
    ) async {
      final pages = GlobalKey<_PagesState>();
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildKanaruTheme(brightness: Brightness.light),
          home: _Pages(key: pages, removeAfterRefuse: true),
        ),
      );
      final navigator = Navigator.of(tester.element(find.byKey(pageKey)));
      final f = await Finger.down(tester, 30);
      await f.move(260);
      await f.up();
      var last = tester.getTopLeft(find.byKey(pageKey)).dx;
      var elapsed = 0;
      for (
        var i = 0;
        i < 40 && find.byKey(pageKey).evaluate().isNotEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 16));
        elapsed += 16;
        if (find.byKey(pageKey).evaluate().isEmpty) break;
        final x = tester.getTopLeft(find.byKey(pageKey)).dx;
        expect(x, greaterThanOrEqualTo(last - 0.5), reason: 'moved left');
        last = x;
      }
      await tester.pumpAndSettle();
      expect(find.byKey(pageKey), findsNothing);
      expect(navigator.userGestureInProgress, isFalse);
      // It leaves on the release settle, not on the shorter page-out.
      expect(elapsed, greaterThanOrEqualTo(300));
    }, variant: _both);
  });

  group('motion and layout changes while a finger holds the page', () {
    testWidgets('motion off: follows the finger, leaves at once', (
      tester,
    ) async {
      final app = BackSwipeApp(motionOff: ValueNotifier(true));
      await app.open(tester);
      final f = await Finger.down(tester, 30);
      await f.move(40, steps: 2, ms: 16);
      final start = app.edge(tester);
      await f.move(120, steps: 4, ms: 16);
      expect(app.edge(tester) - start, closeTo(120, 1));
      await f.move(100, steps: 4, ms: 16);
      await f.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.byKey(pageKey), findsNothing);
      expect(app.gestureOpen, isFalse);
    }, variant: _both);

    testWidgets('motion off: released before half it is at rest at once', (
      tester,
    ) async {
      final app = BackSwipeApp(motionOff: ValueNotifier(true));
      await app.open(tester);
      final f = await Finger.down(tester, 30);
      await f.move(100);
      await f.up();
      await tester.pump();
      expect(app.edge(tester), 0);
      expect(app.gestureOpen, isFalse);
    }, variant: _both);

    testWidgets('motion turned off while held: the release is instant', (
      tester,
    ) async {
      final motion = ValueNotifier(false);
      final app = BackSwipeApp(motionOff: motion);
      await app.open(tester);
      final f = await Finger.down(tester, 30);
      await f.move(260);
      motion.value = true;
      await tester.pump();
      await f.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.byKey(pageKey), findsNothing);
    }, variant: _both);

    testWidgets('rotation while held keeps the drag', (tester) async {
      final app = BackSwipeApp();
      await app.open(tester, window: const Size(400, 800));
      final f = await Finger.down(tester, 30, y: 200);
      await f.move(60, steps: 3, ms: 16);
      tester.view.physicalSize = const Size(800, 400);
      await tester.pump();
      expect(app.gestureOpen, isTrue);
      final before = app.edge(tester);
      await f.move(100, steps: 4, ms: 16);
      expect(app.edge(tester) - before, closeTo(100, 1));
      await f.move(400, steps: 4, ms: 16);
      await f.up();
      await tester.pumpAndSettle();
      expect(find.byKey(pageKey), findsNothing);
    }, variant: _both);
  });
}
