import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';
import 'k_secondary_tab_bar_support.dart';

void main() {
  testWidgets('exposes selection and mutually exclusive tabs', (tester) async {
    useWindow(tester, phoneSize);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(tabBar(tabLabels(3), 1, (_) {})));
    expect(bySelected('Tab 1'), findsOneWidget);
    expect(bySelected('Tab 0'), findsNothing);
    final node = tester.getSemantics(find.bySemanticsLabel('Tab 0'));
    expect(
      node,
      isSemantics(
        label: 'Tab 0',
        isButton: true,
        isSelected: false,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('tap selects a tab', (tester) async {
    useWindow(tester, phoneSize);
    final taps = <int>[];
    await tester.pumpWidget(host(tabBar(tabLabels(3), 0, taps.add)));
    await tester.tap(find.text('Tab 2'));
    expect(taps, [2]);
  });

  testWidgets('arrow, Home and End keys select and move focus', (tester) async {
    useWindow(tester, phoneSize);
    await tester.pumpWidget(host(const TabBarHost(4)));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(bySelected('Tab 1'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(bySelected('Tab 3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(bySelected('Tab 2'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(bySelected('Tab 0'), findsOneWidget);
  });

  testWidgets('only the selected tab is in the Tab order', (tester) async {
    useWindow(tester, phoneSize);
    await tester.pumpWidget(
      host(
        Column(
          children: [
            const TextField(key: ValueKey('before')),
            tabBar(tabLabels(3), 1, (_) {}),
            const TextField(key: ValueKey('after')),
          ],
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('before')));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'secondary tab 1');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    final after = tester.state<EditableTextState>(
      find.descendant(
        of: find.byKey(const ValueKey('after')),
        matching: find.byType(EditableText),
      ),
    );
    expect(after.widget.focusNode.hasFocus, isTrue);
  });
}
