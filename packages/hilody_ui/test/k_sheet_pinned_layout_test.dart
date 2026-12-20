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
              header: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 48, child: Text('Pinned Header')),
                  TextField(controller: controller, focusNode: focusNode),
                ],
              ),
              pinnedBuilder: (_, scrollController) => ListView.builder(
                controller: scrollController,
                itemCount: 30,
                itemBuilder: (_, i) =>
                    SizedBox(height: 48, child: Text('Row $i')),
              ),
              unpinnedSliversBuilder: (_) => [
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
      await Scrollable.ensureVisible(
        tester.element(find.text('Row 25')),
        alignment: 0.5,
      );
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('Pinned Header')).dy,
        equals(headerTopBefore),
      );

      // Shrink below threshold: header folds into the single CustomScrollView
      // while preserving TextField state, focus, and scroll position.
      await tester.pumpWidget(build(150));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(controller.text, 'initial');
      expect(focusNode.hasFocus, isTrue);
      expect(find.text('Row 25').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'K3: crossing pin threshold preserves scroll position in both directions without re-scrolling',
    (tester) async {
      Widget build(double height) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: height,
            child: KSheetPinnedLayout(
              header: const SizedBox(height: 100, child: Text('Pinned Header')),
              pinnedBuilder: (_, scrollController) => ListView.builder(
                controller: scrollController,
                itemCount: 30,
                itemBuilder: (_, i) =>
                    SizedBox(height: 48, child: Text('Row $i')),
              ),
              unpinnedSliversBuilder: (_) => [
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

      // Start unpinned (short), scroll all the way to the last row.
      await tester.pumpWidget(build(180));
      await tester.scrollUntilVisible(
        find.text('Row 29'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Row 29'));
      await tester.pump();
      expect(find.text('Row 29').hitTestable(), findsOneWidget);

      // Expand above threshold -> pinned; Row 29 remains visible with no extra scroll.
      await tester.pumpWidget(build(500));
      await tester.pump();
      expect(find.byType(CustomScrollView), findsNothing);
      expect(find.text('Row 29').hitTestable(), findsOneWidget);

      // Shrink back below threshold -> unpinned; Row 29 remains visible with no extra scroll.
      await tester.pumpWidget(build(180));
      await tester.pump();
      expect(find.byType(CustomScrollView), findsOneWidget);
      expect(find.text('Row 29').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'm3: pin threshold tracks measured header height plus scaled minBodyHeight without oscillating',
    (tester) async {
      Widget build(double height, double textScale) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: SizedBox(
              width: 390,
              height: height,
              child: KSheetPinnedLayout(
                minBodyHeight: 84,
                header: const SizedBox(height: 229, child: Text('Tall Header')),
                pinnedBuilder: (_, scrollController) => ListView.builder(
                  controller: scrollController,
                  itemCount: 10,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 80, child: Text('Item $i')),
                ),
                unpinnedSliversBuilder: (_) => [
                  SliverList.builder(
                    itemCount: 10,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 80, child: Text('Item $i')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // At 200% text with a 229 dp header and 84 dp minBodyHeight, threshold is
      // 229 + 168 = 397 dp: a 465 dp portrait sheet with keyboard stays pinned.
      await tester.pumpWidget(build(465, 2.0));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.byType(CustomScrollView), findsNothing);
      }
      expect(find.text('Item 0').hitTestable(), findsOneWidget);

      // Just below 397 dp (e.g. 380 dp) unpins cleanly without oscillating.
      await tester.pumpWidget(build(380, 2.0));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.byType(CustomScrollView), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );
}
