import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  testWidgets('taps run onPressed; null disables it', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      host(
        KDestructiveButton(onPressed: () => taps++, child: const Text('Del')),
      ),
    );
    await tester.tap(find.text('Del'));
    expect(taps, 1);

    await tester.pumpWidget(
      host(const KDestructiveButton(onPressed: null, child: Text('Del'))),
    );
    await tester.tap(find.text('Del'));
    expect(taps, 1);
    expect(
      tester.getSemantics(find.byType(FilledButton)),
      isSemantics(isButton: true, isEnabled: false, label: 'Del'),
    );
  });
}
