import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

const _contentKey = ValueKey('toast-host-content');

Widget _opener() => Builder(
  builder: (context) => TextButton(
    onPressed: () => showKSideSheet<void>(
      context,
      builder: (_) => KSheetToastHost(
        child: Center(
          key: _contentKey,
          child: TextButton(
            autofocus: true,
            onPressed: () {},
            child: const Text('inside'),
          ),
        ),
      ),
    ),
    child: const Text('open'),
  ),
);

void main() {
  testWidgets('Esc closes a side sheet while focus is on a control in its '
      'toast host (desktop scaffold)', (tester) async {
    useWindow(tester, const Size(1400, 800));
    await tester.pumpWidget(host(_opener()));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // Focus sits on the button inside the host, below its scaffold.
    expect(find.byKey(_contentKey), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(_contentKey), findsNothing);
  });
}
