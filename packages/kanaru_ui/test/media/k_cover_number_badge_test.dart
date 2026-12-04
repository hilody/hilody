import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Color _fill(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(
    find.descendant(
      of: find.byType(KCoverNumberBadge),
      matching: find.byType(DecoratedBox),
    ),
  );
  return (box.decoration as BoxDecoration).color!;
}

void main() {
  testWidgets('shows the number', (tester) async {
    await tester.pumpWidget(host(const KCoverNumberBadge(number: 12)));
    expect(find.text('12'), findsOneWidget);
  });

  testWidgets('a top rank uses primary, others the scrim', (tester) async {
    await tester.pumpWidget(
      host(const KCoverNumberBadge(number: 1, top: true)),
    );
    final scheme = Theme.of(tester.element(find.byType(KCoverNumberBadge)))
        .colorScheme;
    expect(_fill(tester), scheme.primary);
    await tester.pumpWidget(host(const KCoverNumberBadge(number: 4)));
    expect(_fill(tester), scheme.scrim.withValues(alpha: 0.55));
  });

  testWidgets('text scale is clamped to 1.3', (tester) async {
    await tester.pumpWidget(
      host(const KCoverNumberBadge(number: 3), textScale: 2),
    );
    final text = tester.widget<Text>(find.text('3'));
    expect(text.textScaler!.scale(10), 13);
  });
}
