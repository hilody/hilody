import 'package:flutter_test/flutter_test.dart';

import '../../../support/async_settle.dart';

/// Lets a menu finish loading and its route animate in. Call after the tap
/// that opens it.
Future<void> pumpMenu(WidgetTester tester) => settleIo(
  tester,
  rounds: 4,
  step: const Duration(milliseconds: 100),
  andSettle: true,
);

/// Taps a menu row, scrolling to it first: a long menu opens at 60 % of the
/// window.
Future<void> tapMenuRow(WidgetTester tester, Finder row) async {
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
}
