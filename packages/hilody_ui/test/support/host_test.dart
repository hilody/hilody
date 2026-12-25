import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'host.dart';
import 'scaled_host.dart';

void main() {
  for (final (name, build) in [
    ('host', () => host(const Text('a'), textScale: 2, boldText: true)),
    ('scaledHost', () => scaledHost(const Text('a'), textScale: 2)),
  ]) {
    testWidgets('$name: a dialog gets the text scale', (tester) async {
      await tester.pumpWidget(build());
      showDialog<void>(
        context: tester.element(find.text('a')),
        builder: (_) => const Text('dialog'),
      );
      await tester.pumpAndSettle();
      final dialog = tester.element(find.text('dialog'));
      expect(MediaQuery.textScalerOf(dialog).scale(10), 20);
    });
  }
}
