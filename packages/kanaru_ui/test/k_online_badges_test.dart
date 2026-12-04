import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('is 24 x 24 at text scale $scale', (tester) async {
      await tester.pumpWidget(
        host(
          const Center(child: KWebImageBadge(label: 'Ảnh từ mạng (Wikipedia)')),
          textScale: scale,
        ),
      );
      expect(tester.getSize(find.byType(KWebImageBadge)), const Size(24, 24));
    });
  }

  testWidgets('draws the globe in white at the xs icon size', (tester) async {
    await tester.pumpWidget(
      host(const Center(child: KWebImageBadge(label: 'Ảnh từ mạng'))),
    );
    final icon = tester.widget<Icon>(find.byType(Icon));
    expect(icon.icon, KIcons.online);
    expect(icon.size, KIconSize.xs);
    expect(icon.color, Colors.white);
  });

  testWidgets('screen readers hear the label once', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        const Center(child: KWebImageBadge(label: 'Ảnh từ mạng (Wikipedia)')),
      ),
    );
    expect(
      tester.getSemantics(find.byType(KWebImageBadge)),
      isSemantics(label: 'Ảnh từ mạng (Wikipedia)'),
    );
    expect(find.bySemanticsLabel('Ảnh từ mạng (Wikipedia)'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the tooltip shows the label on long press', (tester) async {
    await tester.pumpWidget(
      host(const Center(child: KWebImageBadge(label: 'Ảnh từ mạng'))),
    );
    await tester.longPress(find.byType(KWebImageBadge));
    await tester.pump();
    expect(find.text('Ảnh từ mạng'), findsOneWidget);
  });
}
