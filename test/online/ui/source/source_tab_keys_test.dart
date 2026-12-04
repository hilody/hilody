import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'source_shell_support.dart';

void main() {
  testWidgets('arrows, Home and End move between tabs and pages', (
    tester,
  ) async {
    final h = await pumpSource(tester, tabsPage(4), width: 900);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(h.page.selects, [1]);
    expect(find.text('Blinding Lights T1'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(h.page.selects, [1, 3]);
    expect(find.text('Blinding Lights T3'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(h.page.selects, [1, 3, 2, 0]);
    expect(find.text('Blinding Lights T0'), findsWidgets);
  });
}
