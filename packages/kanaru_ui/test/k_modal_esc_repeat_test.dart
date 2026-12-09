import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

Route<void> _route(String name, {VoidCallback? onClose}) =>
    MaterialPageRoute<void>(
      builder: (context) => KModalEscScope(
        child: Scaffold(body: Center(child: Text(name))),
      ),
    );

void main() {
  testWidgets('a held Esc closes only the top of two stacked routes', (
    tester,
  ) async {
    useWindow(tester, const Size(800, 600));
    await tester.pumpWidget(host(const SizedBox()));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(navigator.push(_route('lower')));
    await tester.pumpAndSettle();
    unawaited(navigator.push(_route('upper')));
    await tester.pumpAndSettle();
    expect(find.text('upper'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.text('upper'), findsNothing);
    expect(find.text('lower'), findsOneWidget, reason: 'the repeat stopped');
  });
}
