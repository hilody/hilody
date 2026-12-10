import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';
import 'fast_scroll_support.dart';

const _label = 'Fast scroll';

void main() {
  testWidgets('the slider is in the semantics tree while the thumb is hidden', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await openFast(tester, sections: groupsOf(1000), scrolled: false);
    expect(byFastScrollSlider(_label), findsOneWidget);
    final node = tester.getSemantics(byFastScrollSlider(_label));
    expect(node.label, _label);
    expect(node.value, 'G0');
    handle.dispose();
  });

  testWidgets(
    'hidden thumb takes no touch; shown thumb takes it; it hides again',
    (tester) async {
      final h = await openFast(
        tester,
        sections: groupsOf(1000),
        scrolled: false,
      );
      // Hidden: a tap at the right edge reaches the row (its more button).
      await tester.tapAt(const Offset(380, 20));
      expect(h.taps, [0]);

      h.scroll.jumpTo(5000);
      await tester.pump();
      final at = tester.getCenter(byFastScrollSlider(_label));
      h.taps.clear();
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(h.taps, isEmpty, reason: 'the thumb took the tap');
      expect(
        find.text('Jump to'),
        findsOneWidget,
        reason: 'tap opens the sheet',
      );
      await tester.tap(find.text('G3'));
      await tester.pumpAndSettle();

      await tester.pump(KMotion.fastScrollHideDelay);
      await tester.pump(KMotion.fast);
      await tester.tapAt(const Offset(380, 780));
      expect(h.taps, isNotEmpty, reason: 'hidden again: the row gets the tap');
      await settleFast(tester);
    },
  );

  testWidgets('a tap without sections opens no sheet and does not scroll', (
    tester,
  ) async {
    final h = await openFast(tester);
    final before = h.scroll.offset;
    await tester.tapAt(tester.getCenter(byFastScrollSlider(_label)));
    await tester.pumpAndSettle();
    expect(find.text('Jump to'), findsNothing);
    expect(h.scroll.offset, before);
    await settleFast(tester);
  });

  testWidgets('dragging the thumb scrolls in proportion and shows the bubble', (
    tester,
  ) async {
    final h = await openFast(tester, sections: groupsOf(1000));
    final max = h.scroll.position.maxScrollExtent;
    final start = h.scroll.offset;
    final g = await tester.startGesture(
      tester.getCenter(byFastScrollSlider(_label)),
    );
    expect(byFastScrollBubble(), findsNothing, reason: 'a touch is not a drag');
    await g.moveBy(const Offset(0, 10));
    await g.moveBy(const Offset(0, 90));
    await tester.pump();
    // Travel is the window minus the 56 dp thumb.
    expect(h.scroll.offset, closeTo(start + 100 / (800 - 56) * max, 1));
    final top = [h.target].indexAt(h.scroll.offset, max)!;
    expect(byFastScrollBubble('G${top ~/ 40}'), findsOneWidget);
    await g.up();
    await tester.pump();
    expect(byFastScrollBubble(), findsNothing);
    expect(find.text('Jump to'), findsNothing, reason: 'a drag is not a tap');
    await settleFast(tester);
  });

  testWidgets('dragging without sections scrolls but shows no bubble', (
    tester,
  ) async {
    final h = await openFast(tester);
    final start = h.scroll.offset;
    final g = await tester.startGesture(
      tester.getCenter(byFastScrollSlider(_label)),
    );
    await g.moveBy(const Offset(0, 80));
    await tester.pump();
    expect(h.scroll.offset, greaterThan(start));
    expect(byFastScrollBubble(), findsNothing);
    await g.up();
    await settleFast(tester);
  });

  testWidgets('a fling shows the thumb but never the bubble', (tester) async {
    // Mutation proof: showing the bubble from the scroll notifications (any
    // ScrollUpdateNotification) instead of from the thumb drag makes this red.
    final h = await openFast(tester, sections: groupsOf(1000), scrolled: false);
    await tester.fling(find.text('row 3'), const Offset(0, -400), 3000);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(byFastScrollBubble(), findsNothing);
    }
    expect(h.scroll.offset, greaterThan(0));
    await settleFast(tester);
  });

  testWidgets(
    'a diagonal drag on the thumb beats an ancestor horizontal drag',
    (tester) async {
      var sideways = 0;
      final h = await openFast(
        tester,
        sections: groupsOf(1000),
        wrap: (page) => GestureDetector(
          onHorizontalDragUpdate: (_) => sideways++,
          child: page,
        ),
      );
      final start = h.scroll.offset;
      final g = await tester.startGesture(
        tester.getCenter(byFastScrollSlider(_label)),
      );
      await g.moveBy(const Offset(-60, 12));
      await g.moveBy(const Offset(-60, 40));
      await tester.pump();
      expect(sideways, 0);
      expect(h.scroll.offset, greaterThan(start));
      await g.up();
      await settleFast(tester);
    },
  );

  testWidgets('the touch area moves in by the system gesture inset', (
    tester,
  ) async {
    final h = await openFast(
      tester,
      sections: groupsOf(1000),
      wrap: (page) => Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(systemGestureInsets: const EdgeInsets.only(right: 24)),
          child: page,
        ),
      ),
    );
    final rect = tester.getRect(byFastScrollSlider(_label));
    expect(rect.right, 400 - 24);
    h.taps.clear();
    await tester.tapAt(Offset(395, rect.center.dy));
    expect(h.taps, isNotEmpty, reason: 'the strip under the inset is the row');
    await tester.tapAt(rect.center);
    await tester.pumpAndSettle();
    expect(find.text('Jump to'), findsOneWidget);
    await settleFast(tester);
  });

  testWidgets('nothing is drawn or announced for a short list', (tester) async {
    final handle = tester.ensureSemantics();
    final h = await openFast(
      tester,
      rows: 20,
      sections: groupsOf(20),
      scrolled: false,
    );
    expect(byFastScrollSlider(_label), findsNothing);
    h.taps.clear();
    await tester.tapAt(const Offset(380, 30));
    expect(h.taps, [0]);
    handle.dispose();
    await settleFast(tester);
  });

  for (final rows in [0, 1]) {
    testWidgets('$rows rows: no thumb, no error', (tester) async {
      await openFast(tester, rows: rows, scrolled: false);
      expect(byFastScrollSlider(_label), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('enabled: false draws nothing', (tester) async {
    useWindow(tester, fastWindow);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      host(
        fastPage(
          scroll: scroll,
          target: KFastScrollTargetController(),
          sections: groupsOf(1000),
          enabled: false,
        ),
      ),
    );
    scroll.jumpTo(5000);
    await tester.pump();
    expect(byFastScrollSlider(_label), findsNothing);
  });
}
