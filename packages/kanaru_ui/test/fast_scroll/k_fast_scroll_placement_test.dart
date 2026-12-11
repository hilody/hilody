import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/fast_scroll/k_fast_scroll_bar.dart';
import 'package:kanaru_ui/src/widgets/fast_scroll/k_fast_scroll_flash.dart';

import '../support/finders.dart';
import 'fast_scroll_support.dart';

void _insideScroller(WidgetTester tester) {
  final area = tester.getRect(find.byType(KFastScroller));
  final bubble = tester.getRect(byFastScrollBubble());
  expect(bubble.top, greaterThanOrEqualTo(area.top));
  expect(bubble.bottom, lessThanOrEqualTo(area.bottom));
  expect(bubble.left, greaterThanOrEqualTo(area.left));
  expect(bubble.right, lessThanOrEqualTo(area.right));
}

void main() {
  group('mobile bubble', () {
    for (final end in ['top', 'bottom']) {
      testWidgets('stays inside the list with the thumb at the $end', (
        tester,
      ) async {
        final h = await openFast(tester, sections: groupsOf(1000));
        final g = await tester.startGesture(
          tester.getCenter(byFastScrollSlider('Fast scroll')),
        );
        await g.moveBy(Offset(0, end == 'top' ? -10 : 10));
        await g.moveBy(Offset(0, end == 'top' ? -2000 : 2000));
        await tester.pump();
        expect(
          h.scroll.offset,
          end == 'top' ? 0 : h.scroll.position.maxScrollExtent,
        );
        _insideScroller(tester);
        await g.up();
        await settleFast(tester);
      });
    }
  });

  group('desktop bar', () {
    for (final end in ['top', 'bottom']) {
      testWidgets('bubble stays inside the list with the thumb at the $end', (
        tester,
      ) async {
        final h = await openDesktop(tester, sections: groupsOf(1000));
        if (end == 'bottom') {
          h.scroll.jumpTo(h.scroll.position.maxScrollExtent);
          await tester.pump();
        }
        final win = tester.view.physicalSize / tester.view.devicePixelRatio;
        final x = win.width - KFastScrollBar.restInset - 3;
        final g = await tester.startGesture(
          Offset(x, end == 'top' ? 20 : win.height - 20),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 50));
        await g.moveBy(Offset(0, end == 'top' ? -3 : 3));
        await g.moveBy(Offset(0, end == 'top' ? -3 : 3));
        await tester.pump();
        expect(byFastScrollBubble(), findsOneWidget);
        _insideScroller(tester);
        await g.up();
        await tester.pump();
      });
    }

    testWidgets('the thumb sits inset from the window edge, tighter on hover', (
      tester,
    ) async {
      final h = await openDesktop(tester, sections: groupsOf(1000));
      final bar = tester.state<KFastScrollBarState>(
        find.byWidgetPredicate((w) => w is KFastScrollBar),
      );
      expect(bar.currentInset, KFastScrollBar.restInset);
      expect(KFastScrollBar.restInset, greaterThan(0));
      final win = tester.view.physicalSize / tester.view.devicePixelRatio;
      final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: const Offset(200, 400));
      addTearDown(g.removePointer);
      await g.moveTo(Offset(win.width - KFastScrollBar.restInset - 3, 20));
      await tester.pump();
      expect(bar.currentThickness, KFastScrollBar.hoverThickness);
      expect(bar.currentInset, KFastScrollBar.hoverInset);

      // The drawn thumb spans [w - 14, w - 4] while hovered: the 4 dp gap at
      // the window edge is not part of it, a point inside it is.
      final gap = await tester.startGesture(
        Offset(win.width - 2, 20),
        kind: PointerDeviceKind.mouse,
      );
      await gap.moveBy(const Offset(0, 40));
      await gap.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(h.scroll.offset, 0, reason: 'the gap is not the thumb');
      await gap.up();
      await tester.pump();

      final thumb = await tester.startGesture(
        Offset(win.width - 6, 20),
        kind: PointerDeviceKind.mouse,
      );
      await thumb.moveBy(const Offset(0, 40));
      await thumb.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(h.scroll.offset, greaterThan(0), reason: 'inside the thumb');
      await thumb.up();
      await tester.pump();
    });
  });

  testWidgets('the jump flash paints under the list, not over it', (
    tester,
  ) async {
    await openFast(tester, sections: groupsOf(1000));
    await tester.tap(byFastScrollSlider('Fast scroll'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('G3'));
    await tester.pump();
    await tester.pump(KMotion.normal);
    expect(byFastScrollFlash, findsOneWidget);
    final stack = tester.widget<Stack>(
      find.ancestor(of: byFastScrollFlash, matching: find.byType(Stack)).first,
    );
    final flashAt = stack.children.indexWhere(
      (w) => w is Positioned && w.child is KFastScrollFlash,
    );
    final listAt = stack.children.indexWhere((w) => w is! Positioned);
    expect(flashAt, isNonNegative);
    expect(
      listAt,
      greaterThan(flashAt),
      reason: 'later children paint over earlier ones',
    );
    await tester.pump(KMotion.jumpFlash);
    await settleFast(tester);
  });
}
