import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  testWidgets('is announced and drawn in the error colour', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host(const KErrorLine('Lỗi')));
    final line = find.text('Lỗi');
    expect(
      tester.getSemantics(line),
      isSemantics(label: 'Lỗi', isLiveRegion: true),
    );
    expect(
      tester.widget<Text>(line).style?.color,
      Theme.of(tester.element(line)).colorScheme.error,
    );
    semantics.dispose();
  });
}
