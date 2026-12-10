import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/fast_scroll/k_fast_scroll_bar.dart';

import '../support/finders.dart';
import 'fast_scroll_support.dart';

// Thumb of a list at the top: right edge, near the top of the window.
const _thumb = Offset(1296, 20);

KFastScrollBarState _bar(WidgetTester tester) =>
    tester.state<KFastScrollBarState>(
      find.byWidgetPredicate((w) => w is KFastScrollBar),
    );

Future<TestGesture> _mouse(WidgetTester tester, Offset at) async {
  final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await g.addPointer(location: at);
  addTearDown(g.removePointer);
  await tester.pump();
  return g;
}

void main() {
  testWidgets('a list of 1.5 screens has a bar (no minimum length)', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final h = await openDesktop(tester, rows: 19, sections: groupsOf(19));
    expect(h.scroll.position.maxScrollExtent, greaterThan(0));
    expect(h.scroll.position.maxScrollExtent, lessThan(800));
    expect(_bar(tester).currentThickness, KFastScrollBar.restThickness);
    expect(
      byFastScrollSlider('Fast scroll'),
      findsNothing,
      reason: 'the mobile thumb is not on desktop',
    );
    handle.dispose();
  });

  testWidgets('the bar thickens under the pointer and thins again', (
    tester,
  ) async {
    await openDesktop(tester, sections: groupsOf(1000));
    final g = await _mouse(tester, const Offset(200, 400));
    await g.moveTo(_thumb);
    await tester.pump();
    expect(_bar(tester).currentThickness, KFastScrollBar.hoverThickness);
    await g.moveTo(const Offset(200, 400));
    await tester.pump();
    expect(_bar(tester).currentThickness, KFastScrollBar.restThickness);
  });

  testWidgets('dragging the thumb scrolls and shows the group bubble', (
    tester,
  ) async {
    final h = await openDesktop(tester, sections: groupsOf(1000));
    final g = await tester.startGesture(_thumb, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveBy(const Offset(0, 60));
    await g.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(h.scroll.offset, greaterThan(0));
    final max = h.scroll.position.maxScrollExtent;
    final top = [h.target].indexAt(h.scroll.offset, max)!;
    expect(byFastScrollBubble('G${top ~/ 40}'), findsOneWidget);
    await g.up();
    await tester.pump();
    expect(byFastScrollBubble(), findsNothing);
  });

  testWidgets('the mouse wheel scrolls without a bubble', (tester) async {
    final h = await openDesktop(tester, sections: groupsOf(1000));
    final wheel = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(wheel.hover(const Offset(400, 400)));
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, 300)));
    await tester.pump();
    expect(h.scroll.offset, greaterThan(0));
    expect(byFastScrollBubble(), findsNothing);
  });

  testWidgets('a click on the track below the thumb turns one page', (
    tester,
  ) async {
    final h = await openDesktop(tester, sections: groupsOf(1000));
    final g = await tester.startGesture(
      const Offset(1296, 700),
      kind: PointerDeviceKind.mouse,
    );
    await g.up();
    await tester.pumpAndSettle();
    final page = h.scroll.position.viewportDimension;
    expect(h.scroll.offset, inInclusiveRange(page / 2, page));
    expect(byFastScrollBubble(), findsNothing);
  });

  testWidgets('200 % text and reduced motion lay out clean', (tester) async {
    final h = await openDesktop(
      tester,
      sections: groupsOf(1000),
      textScale: 2,
      reduceMotion: true,
    );
    final g = await tester.startGesture(_thumb, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveBy(const Offset(0, 60));
    await g.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(byFastScrollBubble(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await g.up();
    expect(h.scroll.offset, greaterThan(0));
  });
}
