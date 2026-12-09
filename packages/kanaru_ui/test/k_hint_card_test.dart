import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('renders ($name)', (tester) async {
      useWindow(tester, const Size(360, 800));
      await tester.pumpWidget(
        host(
          const KHintCard(
            icon: KIcons.history,
            title: 'Play a few songs to fill Home',
            body: 'Songs, albums and artists you play will show up here.',
          ),
          brightness: brightness,
          textScale: scale,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Play a few songs to fill Home'), findsOneWidget);
    });
  }

  testWidgets('is one text block for screen readers', (tester) async {
    useWindow(tester, const Size(360, 800));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(const KHintCard(icon: KIcons.history, title: 'Title', body: 'Body')),
    );
    expect(
      find.bySemanticsLabel(RegExp('Title.*Body', dotAll: true)),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('uses the low surface and is not tappable', (tester) async {
    useWindow(tester, const Size(360, 800));
    await tester.pumpWidget(
      host(const KHintCard(icon: KIcons.history, title: 'T', body: 'B')),
    );
    final scheme = Theme.of(tester.element(find.text('T'))).colorScheme;
    expect(
      tester
          .widget<Material>(
            find
                .ancestor(of: find.text('T'), matching: find.byType(Material))
                .first,
          )
          .color,
      scheme.surfaceContainerLow,
    );
    expect(find.byType(InkWell), findsNothing);
  });
}
