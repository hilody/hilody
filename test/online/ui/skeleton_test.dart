import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/ui/states/results_skeleton.dart';
import 'package:material_ui/material_ui.dart';

import 'failure_test_support.dart';

void main() {
  testWidgets('loading keeps the heading and shows the skeleton', (
    tester,
  ) async {
    await openResults(tester, const SearchLoading());
    expect(find.text(resultsTitle), findsOneWidget);
    expect(find.byType(ResultsSkeleton), findsOneWidget);
  });

  testWidgets('no spinner; one "Đang tải" for a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await openResults(tester, const SearchLoading());
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.bySemanticsLabel('Đang tải'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the skeleton goes when the answer comes', (tester) async {
    final (_, search) = await openResults(tester, const SearchLoading());
    search.emit(const SearchEmpty());
    await tester.pumpAndSettle();
    expect(find.byType(ResultsSkeleton), findsNothing);
  });
}
