import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  testWidgets('shows the text after the globe and reads only the text', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(const KDetailSourceLine(text: 'Từ Audius · plugin Audius')),
    );
    final icon = tester.getRect(find.byType(Icon));
    final text = tester.getRect(find.text('Từ Audius · plugin Audius'));
    expect(icon.right, lessThanOrEqualTo(text.left));
    expect(icon.center.dy, moreOrLessEquals(text.center.dy, epsilon: 1));
    expect(find.bySemanticsLabel('Từ Audius · plugin Audius'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('wraps at 200 % text without overflow', (tester) async {
    await tester.pumpWidget(
      host(
        const SizedBox(
          width: 200,
          child: KDetailSourceLine(
            text: 'Từ một nguồn có cái tên rất dài · plugin của nguồn đó',
          ),
        ),
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.textContaining('Từ một')).height,
      greaterThan(30),
    );
    // The globe stays centred on the first wrapped line, not stuck at the top.
    final icon = tester.getRect(find.byType(Icon));
    final text = tester.getRect(find.textContaining('Từ một'));
    expect(icon.top, greaterThan(text.top));
  });
}
