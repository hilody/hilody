import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Widget _icon({bool held = false}) => Center(
  child: KDotIcon(icon: KIcons.sleepTimerActive, held: held),
);

void main() {
  testWidgets('a 24 dp icon with a 7 dp dot at its top right', (tester) async {
    await tester.pumpWidget(host(_icon()));
    final box = tester.getRect(find.byType(KDotIcon));
    expect(box.size, const Size(24, 24));
    expect(tester.widget<Icon>(find.byType(Icon)).size, 24);
    final dot = tester.getRect(find.byKey(KDotIcon.dotKey));
    expect(dot.size, const Size(7, 7));
    // The dot hangs 1 dp over the top and 2 dp past the right edge.
    expect(dot.top, box.top - 1);
    expect(dot.right, box.right + 2);
  });

  testWidgets('icon and dot are primary', (tester) async {
    await tester.pumpWidget(host(_icon()));
    final scheme = Theme.of(tester.element(find.byType(KDotIcon))).colorScheme;
    expect(tester.widget<Icon>(find.byType(Icon)).color, scheme.primary);
    final dot = tester.widget<DecoratedBox>(find.byKey(KDotIcon.dotKey));
    expect((dot.decoration as BoxDecoration).color, scheme.primary);
  });

  testWidgets('held: icon and dot are onSurfaceVariant at 70 %', (
    tester,
  ) async {
    await tester.pumpWidget(host(_icon(held: true)));
    final scheme = Theme.of(tester.element(find.byType(KDotIcon))).colorScheme;
    final held = scheme.onSurfaceVariant.withValues(alpha: 0.7);
    expect(tester.widget<Icon>(find.byType(Icon)).color, held);
    final dot = tester.widget<DecoratedBox>(find.byKey(KDotIcon.dotKey));
    expect((dot.decoration as BoxDecoration).color, held);
  });

  testWidgets('decorative: no semantics node of its own', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_icon()));
    expect(tester.getSemantics(find.byType(KDotIcon)).label, isEmpty);
    handle.dispose();
  });
}
