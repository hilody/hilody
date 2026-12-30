import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  testWidgets(
    'a lazy sheet list builds only the rows near the top, at most 75 %',
    (tester) async {
      useWindow(tester, const Size(400, 800));
      final built = <int>[];
      await tester.pumpWidget(
        host(
          KSheetLazyList(
            itemCount: 100,
            itemBuilder: (context, i) {
              built.add(i);
              return const SizedBox(height: 100);
            },
          ),
        ),
      );
      expect(built, isNotEmpty);
      expect(built.length, lessThan(20));
      expect(tester.getSize(find.byType(KSheetLazyList)).height, 600);
    },
  );
}
