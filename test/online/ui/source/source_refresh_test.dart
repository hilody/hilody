import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/ui/source/refresh_keys.dart';
import 'package:kanaru/src/online/ui/rows/online_card_row.dart';
import 'package:material_ui/material_ui.dart';

import 'source_shell_support.dart';

Future<void> _ctrlR(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}

final _outside = FocusNode();

/// [RefreshKeys] alone, with a button to take focus outside it.
Future<ValueNotifier<int>> _pumpKeys(
  WidgetTester tester, {
  bool ticking = true,
}) async {
  final count = ValueNotifier(0);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            TextButton(
              focusNode: _outside,
              onPressed: () {},
              child: const Text('outside'),
            ),
            Expanded(
              child: TickerMode(
                enabled: ticking,
                child: RefreshKeys(
                  onRefresh: () => count.value++,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  return count;
}

void main() {
  testWidgets('pull to refresh asks once, keeps the rows, spinner ends', (
    tester,
  ) async {
    final h = await pumpSource(tester, tabsPage(1, rows: 5));
    await tester.fling(
      find.byType(OnlineCardRow).first,
      const Offset(0, 400),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(OnlineCardRow), findsWidgets);
    await tester.pumpAndSettle();
    expect(h.page.refreshes, 1);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
  });

  testWidgets(
    'F5 and Ctrl+R with the focus inside the page refresh once each',
    (tester) async {
      final h = await pumpSource(tester, tabsPage(2));
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      expect(h.page.refreshes, 1);
      await _ctrlR(tester);
      expect(h.page.refreshes, 2);
    },
  );

  testWidgets('F5 and Ctrl+R with the focus outside the page refresh', (
    tester,
  ) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    final h = await pumpSource(
      tester,
      tabsPage(2),
      outside: Focus(focusNode: node, child: const SizedBox(height: 4)),
    );
    node.requestFocus();
    await tester.pump();
    expect(node.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(h.page.refreshes, 1);
    await _ctrlR(tester);
    expect(h.page.refreshes, 2);
  });

  testWidgets('building the page does not take focus', (tester) async {
    await pumpSource(tester, tabsPage(2));
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      isNot('online source page'),
    );
  });

  testWidgets('other keys do not refresh', (tester) async {
    final count = await _pumpKeys(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    expect(count.value, 0);
  });

  testWidgets('a paused page lets go of the keys and takes them back', (
    tester,
  ) async {
    var count = await _pumpKeys(tester, ticking: false);
    _outside.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(count.value, 0);
    count = await _pumpKeys(tester);
    _outside.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(count.value, 1);
  });

  testWidgets('a removed page no longer answers the keys', (tester) async {
    final h = await pumpSource(tester, tabsPage(2));
    await tester.pumpWidget(const SizedBox());
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await _ctrlR(tester);
    expect(h.page.refreshes, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a dialog over the page keeps the keys', (tester) async {
    final count = ValueNotifier(0);
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return Scaffold(
              body: RefreshKeys(
                onRefresh: () => count.value++,
                child: const SizedBox.expand(),
              ),
            );
          },
        ),
      ),
    );
    showDialog<void>(context: ctx, builder: (_) => const AlertDialog());
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(count.value, 0);
  });
}
