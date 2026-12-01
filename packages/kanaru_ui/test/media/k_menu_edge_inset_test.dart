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

  testWidgets('the transparent panel leaves room for the shadow', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topLeft,
          child: KMenuEdgeInset.surface(
            color: const Color(0xFFEEEEEE),
            child: const SizedBox(width: 100, height: 40),
          ),
        ),
      ),
    );
    final surface = tester.getRect(find.byType(Material).last);
    final panel = tester.getRect(find.byType(Padding).last);
    expect(surface.top - panel.top, KMenuEdgeInset.shadowRoom);
    expect(panel.bottom - surface.bottom, KMenuEdgeInset.shadowRoom);
    expect(KMenuEdgeInset.alignmentOffset.dy, -KMenuEdgeInset.shadowRoom);
    expect(KMenuEdgeInset.shadowRoom, greaterThanOrEqualTo(8));
  });

  test('the panel has no surface of its own', () {
    final style = KMenuEdgeInset.style();
    expect(style.backgroundColor?.resolve({}), Colors.transparent);
    expect(style.elevation?.resolve({}), 0);
  });
}
