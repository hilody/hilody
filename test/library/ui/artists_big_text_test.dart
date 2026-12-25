import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/detail_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

Future<LibraryHarness> _pump(
  WidgetTester tester,
  double width,
  double scale,
) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/artists',
    width: width,
    header: (page) => Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: page,
      ),
    ),
  );
  await addAlbum(h, 'Blue', 'Zed', tracks: 1);
  await h.settle(tester);
  return h;
}

void main() {
  testWidgets('wide, 150 %: the count and the sort group share one line', (
    tester,
  ) async {
    await _pump(tester, 1300, 1.5);
    expect(tester.getSize(find.byType(KListSortFilterBar)).height, 40);
    await unmountApp(tester);
  });

  testWidgets('360 dp, 200 %: the album artist count is whole', (tester) async {
    final h = await _pump(tester, 360, 2);
    await tester.tap(find.byType(ListSortChip).first);
    await h.settle(tester);
    await tester.tap(find.text('Album artists').last);
    await h.settle(tester);
    final count = find.descendant(
      of: find.textContaining('1 album artist'),
      matching: find.byType(RichText),
    );
    expect(
      tester.renderObject<RenderParagraph>(count).didExceedMaxLines,
      isFalse,
    );
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });
}
