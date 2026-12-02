import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  Future<double> widthOf(
    WidgetTester tester,
    double contentWidth, {
    Size screen = const Size(1000, 600),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = screen;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topLeft,
          child: KMenuWidth(
            child: Row(
              children: [
                Expanded(child: SizedBox(width: contentWidth, height: 10)),
              ],
            ),
          ),
        ),
      ),
    );
    return tester.getSize(find.byType(KMenuWidth)).width;
  }

  testWidgets('narrow content stays at the minimum', (tester) async {
    expect(await widthOf(tester, 50), KLayout.anchoredPickerMinWidth);
  });

  testWidgets('content between the bounds sets the width', (tester) async {
    expect(await widthOf(tester, 300), 300);
  });

  testWidgets('wide content stops at the maximum', (tester) async {
    expect(await widthOf(tester, 900), KLayout.anchoredPickerMaxWidth);
  });

  testWidgets('a small screen keeps 16 dp on each side', (tester) async {
    expect(await widthOf(tester, 900, screen: const Size(300, 600)), 268);
  });
}
