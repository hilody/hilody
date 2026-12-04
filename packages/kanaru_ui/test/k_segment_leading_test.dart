import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  testWidgets('a segment shows its leading picture and speaks only its label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        KSegmented<String>(
          segments: const [
            KSegment(
              value: 'plugin',
              label: 'Của plugin',
              leading: SizedBox(key: ValueKey('dots'), width: 12, height: 12),
            ),
            KSegment(value: 'mine', label: 'Màu của tôi'),
          ],
          value: 'plugin',
          onChanged: (_) {},
        ),
      ),
    );
    expect(find.byKey(const ValueKey('dots')), findsOneWidget);
    expect(find.text('Của plugin'), findsOneWidget);
    expect(find.bySemanticsLabel('Của plugin'), findsOneWidget);
    handle.dispose();
  });
}
