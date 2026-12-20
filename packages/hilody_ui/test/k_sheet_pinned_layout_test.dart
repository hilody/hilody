import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'pins header when tall and folds it into scroll view when short',
    (tester) async {
      final controller = TextEditingController(text: 'initial');
      addTearDown(controller.dispose);
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      Widget build(double height) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: height,
            child: KSheetPinnedLayout(
              minPinnedHeight: 300,
              header: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 48, child: Text('Pinned Header')),
                  TextField(controller: controller, focusNode: focusNode),
                ],
              ),
              pinnedBody: ListView.builder(
                itemCount: 30,
                itemBuilder: (_, i) =>
                    SizedBox(height: 48, child: Text('Row $i')),
              ),
              unpinnedSlivers: [
                SliverList.builder(
                  itemCount: 30,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 48, child: Text('Row $i')),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.pumpWidget(build(500));
      focusNode.requestFocus();
      await tester.pump();
      expect(focusNode.hasFocus, isTrue);

      final headerTopBefore = tester.getTopLeft(find.text('Pinned Header')).dy;
      await tester.scrollUntilVisible(
        find.text('Row 25'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(
        tester.getTopLeft(find.text('Pinned Header')).dy,
        equals(headerTopBefore),
      );

      // Shrink below threshold: header folds into the single CustomScrollView
      // while preserving TextField state and focus via the stable GlobalKey.
      await tester.pumpWidget(build(150));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(controller.text, 'initial');
      expect(focusNode.hasFocus, isTrue);

      await tester.scrollUntilVisible(
        find.text('Row 25'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Row 25').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
