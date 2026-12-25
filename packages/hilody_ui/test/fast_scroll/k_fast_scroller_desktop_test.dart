import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/fast_scroll/k_fast_scroll_bar.dart';

import '../support/finders.dart';
import 'fast_scroll_support.dart';

// Thumb of a list at the top: 6 dp thin thumb, 6 dp from the right edge.
const _thumb = Offset(1291, 20);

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
    handle.dispose();
  });

  testWidgets('the bar is a slider: value follows the group, steps jump', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final h = await openDesktop(tester, sections: groupsOf(1000));
    final slider = byFastScrollSlider('Fast scroll');
    expect(tester.getSemantics(slider).value, 'G0');
    performSemantics(tester, slider, SemanticsAction.increase);
    await tester.pump();
    final max = h.scroll.position.maxScrollExtent;
    expect(h.scroll.offset, [h.target].offsetOf(40, max));
    expect(tester.getSemantics(slider).value, 'G1');
    performSemantics(tester, slider, SemanticsAction.decrease);
    await tester.pump();
    expect(h.scroll.offset, [h.target].offsetOf(0, max));
    handle.dispose();
  });

  testWidgets('a list that does not scroll has no slider', (tester) async {
    final handle = tester.ensureSemantics();
    await openDesktop(tester, rows: 3, sections: groupsOf(3));
    expect(byFastScrollSlider('Fast scroll'), findsNothing);
    handle.dispose();
  });

  testWidgets('a cancelled drag lets go of the bar and the bubble', (
    tester,
  ) async {
    await openDesktop(tester, sections: groupsOf(1000));
    final g = await tester.startGesture(_thumb, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveBy(const Offset(0, 60));
    await g.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(byFastScrollBubble(), findsOneWidget);
    await g.cancel();
    await tester.pump();
    expect(byFastScrollBubble(), findsNothing);
    expect(_bar(tester).currentThickness, KFastScrollBar.restThickness);
  });

  testWidgets('disabling and enabling keeps the scroll position', (
    tester,
  ) async {
    final h = await openToggle(tester, window: desktopWindow);
    expect(h.scroll.offset, 5000);
    h.enabled.value = false;
    await tester.pump();
    expect(h.scroll.offset, 5000);
    h.enabled.value = true;
    await tester.pump();
    expect(h.scroll.offset, 5000);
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
    expect(h.scroll.offset, h.scroll.position.viewportDimension);
    expect(byFastScrollBubble(), findsNothing);
  });

  testWidgets('a click on the track jumps with animations off', (tester) async {
    final h = await openDesktop(
      tester,
      sections: groupsOf(1000),
      reduceMotion: true,
    );
    final g = await tester.startGesture(
      const Offset(1296, 700),
      kind: PointerDeviceKind.mouse,
    );
    await g.up();
    await tester.pump();
    expect(h.scroll.offset, h.scroll.position.viewportDimension);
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
