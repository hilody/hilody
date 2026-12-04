import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

void main() {
  testWidgets('the remove button sits beside reset and runs onRemove', (
    tester,
  ) async {
    var removed = 0;
    await tester.pumpWidget(
      host(
        KCustomiseSheetFrame(
          title: 'Tuỳ chỉnh · Neon',
          closeTooltip: 'Đóng',
          onClose: () {},
          preview: const SizedBox(height: 56),
          resetLabel: 'Đặt lại tất cả về gốc plugin',
          resetEnabled: false,
          onReset: () {},
          removeTooltip: 'Gỡ plugin',
          onRemove: () => removed++,
          children: const [],
        ),
      ),
    );
    expect(find.text('Đặt lại tất cả về gốc plugin'), findsOneWidget);
    await tester.tap(byIconButton('Gỡ plugin'));
    expect(removed, 1);
  });

  testWidgets(
    'without preview and reset only the notice rows and remove show',
    (tester) async {
      await tester.pumpWidget(
        host(
          KCustomiseSheetFrame(
            title: 'Tuỳ chỉnh · Neon',
            closeTooltip: 'Đóng',
            onClose: () {},
            removeTooltip: 'Gỡ plugin',
            onRemove: () {},
            children: const [Text('Không đọc được plugin.')],
          ),
        ),
      );
      expect(find.text('Không đọc được plugin.'), findsOneWidget);
      expect(find.byType(KModalButton), findsNothing);
      expect(byIconButton('Gỡ plugin'), findsOneWidget);
    },
  );

  testWidgets('a reset needs both its label and its callback', (tester) async {
    expect(
      () => KCustomiseSheetFrame(
        title: 't',
        closeTooltip: 'Đóng',
        onClose: () {},
        resetLabel: 'Đặt lại',
        children: const [],
      ),
      throwsAssertionError,
    );
  });

  testWidgets('a lone remove button sits at the far end, like beside reset', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        KCustomiseSheetFrame(
          title: 't',
          closeTooltip: 'Đóng',
          onClose: () {},
          removeTooltip: 'Gỡ plugin',
          onRemove: () {},
          children: const [Text('x')],
        ),
      ),
    );
    final button = tester.getRect(byIconButton('Gỡ plugin'));
    // Right edge of the body (24 dp padding inside the 400 dp window).
    expect(button.right, closeTo(400 - 24, 12));
    expect(button.left, greaterThan(200));
  });

  testWidgets('a lazy sheet list builds only the rows near the top', (
    tester,
  ) async {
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
    expect(tester.getSize(find.byType(KSheetLazyList)).height, 480);
  });
}
