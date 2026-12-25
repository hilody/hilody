import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

double? _value(WidgetTester tester) => tester
    .widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator))
    .value;

void main() {
  testWidgets('runs, and stands still with animations off', (tester) async {
    await tester.pumpWidget(host(const KSpinner()));
    expect(_value(tester), isNull);
    await tester.pumpWidget(host(const KSpinner(), reduceMotion: true));
    await tester.pumpAndSettle();
    expect(_value(tester), KSpinner.stillFill);
  });

  testWidgets('a label is all a screen reader gets', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(const KSpinner(label: 'Loading'), reduceMotion: true),
    );
    expect(tester.getSemantics(find.bySemanticsLabel('Loading')).value, '');
    handle.dispose();
  });
}
