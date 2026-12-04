import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/collections/k_secondary_tab_underline.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import 'k_secondary_tab_bar_support.dart';

Widget _bar(ValueNotifier<double>? position, int selected) => Align(
  alignment: Alignment.topCenter,
  child: KSecondaryTabBar(
    labels: tabLabels(4),
    selectedIndex: selected,
    onSelected: (_) {},
    position: position,
    backTooltip: 'b',
    backLabel: 'b',
    forwardTooltip: 'f',
    forwardLabel: 'f',
  ),
);

/// The underline's x range at the widget's current position.
(double, double) _range(WidgetTester tester) {
  final u = tester.widget<KSecondaryTabUnderline>(
    find.byType(KSecondaryTabUnderline),
  );
  final origin = u.paintKey.currentContext!.findRenderObject()! as RenderBox;
  return KSecondaryTabUnderline.rangeAt(u.position.value, u.markKeys, origin)!;
}

Color _labelColor(WidgetTester tester, String label) =>
    tester.widget<Text>(find.text(label)).style!.color!;

void main() {
  testWidgets('underline and labels follow a fractional position', (
    tester,
  ) async {
    useWindow(tester, phoneSize);
    final pos = ValueNotifier<double>(0);
    addTearDown(pos.dispose);
    await tester.pumpWidget(host(_bar(pos, 0)));
    final at0 = _range(tester);
    pos.value = 1;
    await tester.pump();
    final at1 = _range(tester);
    expect(at1.$1, greaterThan(at0.$1));

    pos.value = 0.5;
    await tester.pump();
    final half = _range(tester);
    expect(half.$1, closeTo((at0.$1 + at1.$1) / 2, 0.01));
    expect(half.$2, closeTo((at0.$2 + at1.$2) / 2, 0.01));

    final primary = Theme.of(tester.element(find.byType(KSecondaryTabBar)))
        .colorScheme
        .primary;
    expect(_labelColor(tester, 'Tab 0'), isNot(primary));
    expect(_labelColor(tester, 'Tab 0'), _labelColor(tester, 'Tab 1'));
    pos.value = 1;
    await tester.pump();
    expect(_labelColor(tester, 'Tab 1'), primary);
  });

  testWidgets('without a position the underline animates to the selection', (
    tester,
  ) async {
    useWindow(tester, phoneSize);
    await tester.pumpWidget(host(_bar(null, 0)));
    final at0 = _range(tester);
    await tester.pumpWidget(host(_bar(null, 2)));
    await tester.pump(const Duration(milliseconds: 20));
    final mid = _range(tester);
    expect(mid.$1, greaterThan(at0.$1));
    await tester.pumpAndSettle();
    final end = _range(tester);
    expect(end.$1, greaterThan(mid.$1));
  });

  testWidgets('animations off moves the underline at once', (tester) async {
    useWindow(tester, phoneSize);
    await tester.pumpWidget(host(_bar(null, 0), reduceMotion: true));
    final at0 = _range(tester);
    await tester.pumpWidget(host(_bar(null, 2), reduceMotion: true));
    await tester.pump();
    final jumped = _range(tester);
    await tester.pumpAndSettle();
    expect(_range(tester).$1, jumped.$1);
    expect(jumped.$1, greaterThan(at0.$1));
  });

  testWidgets(
    'fewer tabs keep the underline on a tab, with or without position',
    (tester) async {
      useWindow(tester, phoneSize);
      for (final withPos in [true, false]) {
        final pos = ValueNotifier<double>(3);
        addTearDown(pos.dispose);
        Widget bar(int n, int sel) => Align(
          alignment: Alignment.topCenter,
          child: KSecondaryTabBar(
            labels: tabLabels(n),
            selectedIndex: sel,
            onSelected: (_) {},
            position: withPos ? pos : null,
            backTooltip: 'b',
            backLabel: 'b',
            forwardTooltip: 'f',
            forwardLabel: 'f',
          ),
        );
        await tester.pumpWidget(host(bar(4, 3)));
        await tester.pumpAndSettle();
        await tester.pumpWidget(host(bar(2, 1)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(_range(tester).$2, greaterThan(_range(tester).$1));
      }
    },
  );

  testWidgets('tap and keyboard still select with a position set', (
    tester,
  ) async {
    useWindow(tester, phoneSize);
    final pos = ValueNotifier<double>(0);
    addTearDown(pos.dispose);
    final picked = <int>[];
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topCenter,
          child: KSecondaryTabBar(
            labels: tabLabels(4),
            selectedIndex: 0,
            onSelected: picked.add,
            position: pos,
            backTooltip: 'b',
            backLabel: 'b',
            forwardTooltip: 'f',
            forwardLabel: 'f',
          ),
        ),
      ),
    );
    await tester.tap(find.text('Tab 2'));
    expect(picked, [2]);
    picked.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(picked, [1]);
  });

  testWidgets('a new selection mid-animation retargets without a jump', (
    tester,
  ) async {
    useWindow(tester, phoneSize);
    await tester.pumpWidget(host(_bar(null, 0)));
    await tester.pumpWidget(host(_bar(null, 3)));
    await tester.pump(const Duration(milliseconds: 100));
    final mid = _range(tester);
    await tester.pumpWidget(host(_bar(null, 1)));
    await tester.pump();
    expect(_range(tester).$1, closeTo(mid.$1, 8));
    await tester.pumpAndSettle();
    final end = _range(tester);
    await tester.pumpWidget(host(_bar(null, 1)));
    expect(_range(tester).$1, closeTo(end.$1, 0.01));
  });
}
