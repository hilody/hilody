import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';
import '../support/scaled_host.dart';
import 'fast_scroll_support.dart';

const _label = 'Fast scroll';

class _Rig {
  _Rig({int rows = 1000, KFastScrollReveal? reveal})
    : rows = ValueNotifier(rows),
      reveal = ValueNotifier(reveal);

  final scroll = ScrollController();
  final target = KFastScrollTargetController();
  final ValueNotifier<int> rows;
  final ValueNotifier<KFastScrollReveal?> reveal;

  void dispose() {
    scroll.dispose();
    rows.dispose();
    reveal.dispose();
  }

  Widget page({bool enabled = true}) => ListenableBuilder(
    listenable: Listenable.merge([rows, reveal]),
    builder: (context, _) => KFastScroller(
      controller: scroll,
      targets: [target],
      semanticLabel: _label,
      enabled: enabled,
      reveal: reveal.value,
      child: CustomScrollView(
        controller: scroll,
        slivers: [
          KFastScrollTarget(
            controller: target,
            itemCount: rows.value,
            itemExtent: fastRow,
            sliver: SliverFixedExtentList(
              itemExtent: fastRow,
              delegate: SliverChildBuilderDelegate(
                (context, i) => Text('row $i'),
                childCount: rows.value,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Future<_Rig> _open(
  WidgetTester tester, {
  int rows = 1000,
  KFastScrollReveal? reveal,
  Size window = fastWindow,
  bool enabled = true,
  bool reduceMotion = false,
  double offset = 0,
}) async {
  useWindow(tester, window);
  final rig = _Rig(rows: rows, reveal: reveal);
  addTearDown(rig.dispose);
  await tester.pumpWidget(
    scaledHost(rig.page(enabled: enabled), reduceMotion: reduceMotion),
  );
  if (offset > 0) {
    rig.scroll.jumpTo(offset);
    await tester.pump();
  }
  return rig;
}

int? _flash(WidgetTester tester) => tester
    .state<KFastScrollerState>(find.byType(KFastScroller))
    .debugFlashIndex;

Future<void> _end(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
}

void main() {
  testWidgets('a row in view is tinted without scrolling', (tester) async {
    final rig = await _open(
      tester,
      reveal: const KFastScrollReveal(3, id: 'a'),
    );
    await tester.pump();
    expect(rig.scroll.offset, 0);
    expect(_flash(tester), 3);
    await _end(tester);
  });

  testWidgets('a hidden row is scrolled to the top, then tinted', (
    tester,
  ) async {
    final rig = await _open(
      tester,
      reveal: const KFastScrollReveal(100, id: 'a'),
    );
    await tester.pump();
    expect(rig.scroll.offset, 100 * fastRow);
    expect(_flash(tester), 100);
    await _end(tester);
  });

  testWidgets('a row partly below the view is scrolled to', (tester) async {
    // 800 high window: row 12 spans 768..832.
    final rig = await _open(
      tester,
      reveal: const KFastScrollReveal(12, id: 'a'),
    );
    await tester.pump();
    expect(rig.scroll.offset, 12 * fastRow);
    expect(_flash(tester), 12);
    await _end(tester);
  });

  testWidgets('rows that arrive late are revealed once', (tester) async {
    final rig = await _open(
      tester,
      rows: 0,
      reveal: const KFastScrollReveal(40, id: 'a'),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(_flash(tester), isNull);
    rig.rows.value = 200;
    await tester.pump();
    await tester.pump();
    expect(rig.scroll.offset, 40 * fastRow);
    expect(_flash(tester), 40);
    // The tint runs out and does not come back while more rows arrive.
    await tester.pump(KMotion.revealFlash + const Duration(milliseconds: 50));
    expect(_flash(tester), isNull);
    rig.rows.value = 300;
    await tester.pump();
    await tester.pump();
    expect(_flash(tester), isNull);
    await _end(tester);
  });

  testWidgets('gives up when the rows do not come in time', (tester) async {
    final rig = await _open(
      tester,
      rows: 0,
      reveal: const KFastScrollReveal(40, id: 'a'),
    );
    await tester.pump(KMotion.focusSettle + const Duration(milliseconds: 50));
    rig.rows.value = 200;
    await tester.pump();
    await tester.pump();
    expect(_flash(tester), isNull);
    expect(rig.scroll.offset, 0);
    await _end(tester);
  });

  testWidgets('the same id does not reveal twice; a new id does', (
    tester,
  ) async {
    final rig = await _open(
      tester,
      reveal: const KFastScrollReveal(3, id: 'a'),
    );
    await tester.pump();
    await tester.pump(KMotion.revealFlash + const Duration(milliseconds: 50));
    expect(_flash(tester), isNull);

    rig.reveal.value = const KFastScrollReveal(5, id: 'a');
    await tester.pump();
    await tester.pump();
    expect(_flash(tester), isNull);

    rig.reveal.value = const KFastScrollReveal(5, id: 'b');
    await tester.pump();
    await tester.pump();
    expect(_flash(tester), 5);
    await _end(tester);
  });

  test('the reveal curve holds at the start, then fades to the end', () {
    final hold = KMotion.revealHold.inMilliseconds;
    final total = KMotion.revealFlash.inMilliseconds;
    expect(KMotion.revealFlashCurve.transform(0), 0);
    expect(KMotion.revealFlashCurve.transform(hold / total), 0);
    final mid = KMotion.revealFlashCurve.transform((hold + total) / 2 / total);
    expect(mid, allOf(greaterThan(0), lessThan(1)));
    expect(KMotion.revealFlashCurve.transform(1), 1);
  });

  testWidgets('the tint lasts the whole reveal time', (tester) async {
    await _open(tester, reveal: const KFastScrollReveal(3, id: 'a'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2300));
    expect(_flash(tester), 3);
    await tester.pump(const Duration(milliseconds: 150));
    expect(_flash(tester), isNull);
    await _end(tester);
  });

  testWidgets('a touch in the list ends the tint at once', (tester) async {
    await _open(tester, reveal: const KFastScrollReveal(3, id: 'a'));
    await tester.pump();
    expect(_flash(tester), 3);
    await tester.tapAt(const Offset(20, 300));
    await tester.pump();
    expect(_flash(tester), isNull);
    await _end(tester);
  });

  testWidgets('scrolling alone keeps the tint', (tester) async {
    final rig = await _open(
      tester,
      reveal: const KFastScrollReveal(3, id: 'a'),
    );
    await tester.pump();
    rig.scroll.jumpTo(40);
    await tester.pump();
    expect(_flash(tester), 3);
    await _end(tester);
  });

  testWidgets('an index outside the list reveals nothing', (tester) async {
    final rig = await _open(
      tester,
      rows: 20,
      reveal: const KFastScrollReveal(20, id: 'a'),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(_flash(tester), isNull);
    expect(rig.scroll.offset, 0);
    rig.reveal.value = const KFastScrollReveal(-1, id: 'b');
    await tester.pump();
    await tester.pump();
    expect(_flash(tester), isNull);
    await _end(tester);
  });

  testWidgets('the tint is dropped when the list narrows below its row', (
    tester,
  ) async {
    final rig = await _open(
      tester,
      rows: 100,
      reveal: const KFastScrollReveal(50, id: 'a'),
    );
    await tester.pump();
    expect(_flash(tester), 50);
    rig.rows.value = 10;
    await tester.pump();
    await tester.pump();
    expect(_flash(tester), isNull);
    await _end(tester);
  });

  testWidgets('the same id after a gap with no reveal does not reveal again', (
    tester,
  ) async {
    final rig = await _open(
      tester,
      reveal: const KFastScrollReveal(3, id: 'a'),
    );
    await tester.pump();
    await tester.pump(KMotion.revealFlash + const Duration(milliseconds: 50));
    expect(_flash(tester), isNull);
    rig.scroll.jumpTo(500);
    await tester.pump();

    rig.reveal.value = null;
    await tester.pump();
    rig.reveal.value = const KFastScrollReveal(3, id: 'a');
    await tester.pump();
    await tester.pump();
    expect(_flash(tester), isNull);
    expect(rig.scroll.offset, 500);

    rig.reveal.value = const KFastScrollReveal(3, id: 'b');
    await tester.pump();
    await tester.pump();
    expect(_flash(tester), 3);
    await _end(tester);
  });

  testWidgets('reduced motion: still for a second, then off', (tester) async {
    await _open(
      tester,
      reveal: const KFastScrollReveal(3, id: 'a'),
      reduceMotion: true,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(_flash(tester), 3);
    await tester.pump(const Duration(milliseconds: 150));
    expect(_flash(tester), isNull);
    await _end(tester);
  });

  testWidgets('desktop shell: scrolls and tints too', (tester) async {
    final rig = await _open(
      tester,
      window: desktopWindow,
      reveal: const KFastScrollReveal(100, id: 'a'),
    );
    await tester.pump();
    expect(rig.scroll.offset, 100 * fastRow);
    expect(_flash(tester), 100);
    await _end(tester);
  });

  testWidgets('disabled: tints without a thumb', (tester) async {
    final rig = await _open(
      tester,
      enabled: false,
      reveal: const KFastScrollReveal(100, id: 'a'),
    );
    await tester.pump();
    expect(rig.scroll.offset, 100 * fastRow);
    expect(_flash(tester), 100);
    expect(byFastScrollSlider(_label), findsNothing);
    await _end(tester);
  });

  testWidgets('no reveal: nothing is tinted', (tester) async {
    await _open(tester);
    await tester.pump();
    expect(_flash(tester), isNull);
    await _end(tester);
  });
}
