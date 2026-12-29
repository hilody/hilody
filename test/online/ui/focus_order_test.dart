import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/rows/online_top_result_card.dart';
import 'package:hilody/src/online/ui/states/online_failure_band.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'failure_test_support.dart';

/// Where the primary focus is: the header, the strip or the content.
String? _area() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null) return null;
  if (ctx.findAncestorWidgetOfExactType<PageHeader>() != null) return 'header';
  if (ctx.findAncestorWidgetOfExactType<OnlineFailureBand>() != null) {
    return 'band';
  }
  if (ctx.findAncestorWidgetOfExactType<OnlineTopResultCard>() != null ||
      ctx.findAncestorWidgetOfExactType<OnlineCardRow>() != null) {
    return 'content';
  }
  return null;
}

/// The areas Tab visits, in order, each once.
Future<List<String>> _tabAreas(WidgetTester tester) async {
  final seen = <String>[];
  for (var i = 0; i < 10; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final area = _area();
    if (area != null && (seen.isEmpty || seen.last != area)) seen.add(area);
  }
  return seen;
}

void main() {
  testWidgets('desktop: header, then the strip action, then the content', (
    tester,
  ) async {
    await openResults(
      tester,
      resultsWithFailedPage(pagingFailed(OnlineFailureKind.rateLimited)),
      width: 1280,
    );
    expect((await _tabAreas(tester)).take(3), ['header', 'band', 'content']);
  });

  testWidgets('desktop: a first-page strip comes right after the header', (
    tester,
  ) async {
    await openResults(
      tester,
      failed(OnlineFailureKind.invalidOutput),
      width: 1280,
    );
    final areas = await _tabAreas(tester);
    expect(areas.take(2), ['header', 'band']);
  });
}
