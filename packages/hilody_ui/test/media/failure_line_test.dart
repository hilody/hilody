import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  TextStyle styleOf(WidgetTester tester, String text) =>
      tester.widget<Text>(find.text(text)).style!;

  testWidgets('line3Strong is bold in the title ink, not dimmed', (t) async {
    await t.pumpWidget(
      host(
        const Column(
          children: [
            KMediaCard(title: 'A', line2: 'a', line3: 'plain'),
            KMediaCard(title: 'B', line2: 'b', line3: 'why', line3Strong: true),
          ],
        ),
      ),
    );
    expect(styleOf(t, 'why').fontWeight, FontWeight.w700);
    final scheme = Theme.of(t.element(find.text('why'))).colorScheme;
    expect(styleOf(t, 'why').color, scheme.onSurface);
    expect(styleOf(t, 'plain').fontWeight, isNot(FontWeight.w700));
  });

  testWidgets('detailsColor colours only the details', (t) async {
    const red = Color(0xFFFF0000);
    await t.pumpWidget(
      host(
        const KTimeRow(
          start: Text('0:00'),
          details: ['why'],
          detailsColor: red,
        ),
      ),
    );
    expect(styleOf(t, 'why').color, red);
    final time = DefaultTextStyle.of(t.element(find.text('0:00')));
    expect(time.style.color, isNot(red));
  });
}
