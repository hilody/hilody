import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  testWidgets('the surface sits 16 dp inside the panel', (tester) async {
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: KMenuEdgeInset.surface(
              color: const Color(0xFFEEEEEE),
              child: const SizedBox(height: 40),
            ),
          ),
        ),
      ),
    );
    final rect = tester.getRect(find.byType(Material).last);
    expect(rect.left, KSpace.x4);
    expect(rect.width, 300 - 2 * KSpace.x4);
  });

  test('the panel shifts left by the inset and has no surface', () {
    expect(KMenuEdgeInset.alignmentOffset, const Offset(-KSpace.x4, 0));
    final style = KMenuEdgeInset.style();
    expect(style.backgroundColor?.resolve({}), Colors.transparent);
    expect(style.elevation?.resolve({}), 0);
  });
}
