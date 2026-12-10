import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';
import '../support/scaled_host.dart';
import 'fast_scroll_support.dart';

const _label = 'Fast scroll';

void main() {
  testWidgets(
    'slider value follows the group; increase and decrease jump groups',
    (tester) async {
      final handle = tester.ensureSemantics();
      final h = await openFast(
        tester,
        sections: groupsOf(1000),
        scrolled: false,
      );
      final slider = byFastScrollSlider(_label);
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
      await settleFast(tester);
    },
  );

  testWidgets('assistive focus on the slider shows the thumb', (tester) async {
    final handle = tester.ensureSemantics();
    final h = await openFast(tester, sections: groupsOf(1000), scrolled: false);
    final at = tester.getCenter(byFastScrollSlider(_label));
    await tester.tapAt(const Offset(380, 780));
    expect(h.taps, isNotEmpty, reason: 'hidden: the row gets the tap');
    h.taps.clear();

    performSemantics(
      tester,
      byFastScrollSlider(_label),
      SemanticsAction.didGainAccessibilityFocus,
    );
    await tester.pump();
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(h.taps, isEmpty);
    expect(find.text('Jump to'), findsOneWidget);
    handle.dispose();
    await settleFast(tester);
  });

  testWidgets('sections that change during a drag update the bubble', (
    tester,
  ) async {
    useWindow(tester, fastWindow);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final target = KFastScrollTargetController();
    final sections = ValueNotifier(groupsOf(1000));
    addTearDown(sections.dispose);
    await tester.pumpWidget(
      host(
        ValueListenableBuilder(
          valueListenable: sections,
          builder: (context, s, _) =>
              fastPage(scroll: scroll, target: target, sections: s),
        ),
      ),
    );
    scroll.jumpTo(5000);
    await tester.pump();
    final g = await tester.startGesture(
      tester.getCenter(byFastScrollSlider(_label)),
    );
    await g.moveBy(const Offset(0, 20));
    await g.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(byFastScrollBubble(), findsOneWidget);
    // The scan finds fewer rows: every group is now 100 rows, and then none.
    sections.value = groupsOf(1000, per: 100);
    await tester.pump();
    final top = [target]
        .indexAt(scroll.offset, scroll.position.maxScrollExtent);
    expect(byFastScrollBubble('G${top! ~/ 100}'), findsOneWidget);
    sections.value = KFastScrollSections(sections: const []);
    await tester.pump();
    expect(byFastScrollBubble(), findsNothing);
    expect(tester.takeException(), isNull);
    await g.moveBy(const Offset(0, 10));
    await g.up();
    await settleFast(tester);
  });

  testWidgets(
    'the thumb track stops above a tall bottom inset (selection dock)',
    (tester) async {
      final h = await openFast(
        tester,
        sections: groupsOf(1000),
        scrolled: false,
        wrap: (page) => Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(padding: const EdgeInsets.only(bottom: 300)),
            child: page,
          ),
        ),
      );
      h.scroll.jumpTo(h.scroll.position.maxScrollExtent);
      await tester.pump();
      final rect = tester.getRect(byFastScrollSlider(_label));
      expect(rect.bottom, 800 - 300);
      // Still draggable over the short track.
      final g = await tester.startGesture(rect.center);
      await g.moveBy(const Offset(0, -10));
      await g.moveBy(const Offset(0, -100));
      await tester.pump();
      expect(h.scroll.offset, lessThan(h.scroll.position.maxScrollExtent));
      await g.up();
      await settleFast(tester);
    },
  );

  testWidgets('100k rows: the top of the list and the end are reachable', (
    tester,
  ) async {
    final h = await openFast(
      tester,
      rows: 100000,
      sections: groupsOf(100000, per: 400),
    );
    final g = await tester.startGesture(
      tester.getCenter(byFastScrollSlider(_label)),
    );
    await g.moveBy(const Offset(0, 5));
    await g.moveBy(const Offset(0, 900));
    await tester.pump();
    expect(h.scroll.offset, h.scroll.position.maxScrollExtent);
    expect(byFastScrollBubble('G249'), findsOneWidget);
    await g.up();
    await settleFast(tester);
  });

  testWidgets('a long label makes a wider bubble in smaller type', (
    tester,
  ) async {
    final labels = ['100+ plays', '50-99 plays'];
    final h = await openFast(
      tester,
      sections: KFastScrollSections(
        sections: [
          KFastScrollSection(label: labels[0], firstIndex: 0, count: 500),
          KFastScrollSection(label: labels[1], firstIndex: 500, count: 500),
        ],
      ),
    );
    final g = await tester.startGesture(
      tester.getCenter(byFastScrollSlider(_label)),
    );
    await g.moveBy(const Offset(0, 10));
    await g.moveBy(const Offset(0, 10));
    await tester.pump();
    final long = tester.getSize(byFastScrollBubble());
    expect(long.width, greaterThan(64));
    expect(long.height, 64);
    await g.up();
    expect(h.scroll.offset, greaterThan(0));
    await settleFast(tester);
  });

  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('drag with the bubble ($name) lays out clean', (tester) async {
      await openFast(
        tester,
        sections: groupsOf(1000),
        brightness: brightness,
        textScale: scale,
      );
      final g = await tester.startGesture(
        tester.getCenter(byFastScrollSlider(_label)),
      );
      await g.moveBy(const Offset(0, 10));
      await g.moveBy(const Offset(0, 10));
      await tester.pump();
      expect(byFastScrollBubble(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await g.up();
      await settleFast(tester);
    });
  }

  testWidgets('200 % text: the bubble grows with the text, no overflow', (
    tester,
  ) async {
    await openFast(tester, sections: groupsOf(1000), textScale: 2);
    final g = await tester.startGesture(
      tester.getCenter(byFastScrollSlider(_label)),
    );
    await g.moveBy(const Offset(0, 10));
    await g.moveBy(const Offset(0, 10));
    await tester.pump();
    expect(
      tester.getSize(byFastScrollBubble()).height,
      greaterThanOrEqualTo(64),
    );
    expect(tester.takeException(), isNull);
    await g.up();
    await settleFast(tester);
  });

  testWidgets('reduced motion: shown and hidden at once', (tester) async {
    final h = await openFast(
      tester,
      sections: groupsOf(1000),
      reduceMotion: true,
    );
    final g = await tester.startGesture(
      tester.getCenter(byFastScrollSlider(_label)),
    );
    await g.moveBy(const Offset(0, 10));
    await g.moveBy(const Offset(0, 10));
    await tester.pump();
    expect(byFastScrollBubble(), findsOneWidget);
    await g.up();
    await tester.pump(KMotion.fastScrollHideDelay);
    h.taps.clear();
    await tester.tapAt(const Offset(380, 780));
    expect(h.taps, isNotEmpty);
    await settleFast(tester);
  });

  testWidgets('timers die with the widget: dispose while the thumb is shown', (
    tester,
  ) async {
    await openFast(tester, sections: groupsOf(1000));
    await tester.pumpWidget(const SizedBox());
    // A live hide timer would still be pending when the test ends.
    expect(tester.takeException(), isNull);
  });

  testWidgets('dispose in the middle of a drag leaves nothing behind', (
    tester,
  ) async {
    await openFast(tester, sections: groupsOf(1000));
    final g = await tester.startGesture(
      tester.getCenter(byFastScrollSlider(_label)),
    );
    await g.moveBy(const Offset(0, 10));
    await g.moveBy(const Offset(0, 10));
    await tester.pumpWidget(const SizedBox());
    await g.up();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('disabling and enabling keeps the scroll position', (
    tester,
  ) async {
    final h = await openToggle(tester, window: fastWindow);
    expect(h.scroll.offset, 5000);
    h.enabled.value = false;
    await tester.pump();
    expect(h.scroll.offset, 5000);
    h.enabled.value = true;
    await tester.pump();
    expect(h.scroll.offset, 5000);
    await settleFast(tester);
  });

  testWidgets('a thumb that goes away under a finger lets go of the hold', (
    tester,
  ) async {
    useWindow(tester, fastWindow);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final target = KFastScrollTargetController();
    final rows = ValueNotifier(1000);
    addTearDown(rows.dispose);
    await tester.pumpWidget(
      scaledHost(
        ValueListenableBuilder(
          valueListenable: rows,
          builder: (context, n, _) => fastPage(
            scroll: scroll,
            target: target,
            rows: n,
            sections: groupsOf(n),
          ),
        ),
      ),
    );
    scroll.jumpTo(5000);
    await tester.pump();
    final g = await tester.startGesture(
      tester.getCenter(byFastScrollSlider(_label)),
    );
    await g.moveBy(const Offset(0, 10));
    await g.moveBy(const Offset(0, 10));
    await tester.pump();
    expect(byFastScrollBubble(), findsOneWidget);
    rows.value = 20; // a scan or filter shortens the list under the finger
    await tester.pump();
    await tester.pump();
    rows.value = 1000;
    scroll.jumpTo(5000);
    await tester.pump();
    await tester.pump();
    expect(byFastScrollBubble(), findsNothing, reason: 'no finger is down');
    await g.up();
    await settleFast(tester);
  });

  testWidgets('the sheet jumps to the group it showed, not a moved index', (
    tester,
  ) async {
    useWindow(tester, fastWindow);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final target = KFastScrollTargetController();
    final sections = ValueNotifier(groupsOf(1000, per: 200));
    addTearDown(sections.dispose);
    await tester.pumpWidget(
      scaledHost(
        ValueListenableBuilder(
          valueListenable: sections,
          builder: (context, s, _) =>
              fastPage(scroll: scroll, target: target, sections: s),
        ),
      ),
    );
    scroll.jumpTo(5000);
    await tester.pump();
    await tester.tapAt(tester.getCenter(byFastScrollSlider(_label)));
    await tester.pumpAndSettle();
    sections.value = groupsOf(1000, per: 100); // a scan moved the groups
    await tester.pump();
    await tester.tap(find.text('G3'));
    await tester.pumpAndSettle();
    final max = scroll.position.maxScrollExtent;
    expect(scroll.offset, [target].offsetOf(600, max));
    await settleFast(tester);
  });
}
