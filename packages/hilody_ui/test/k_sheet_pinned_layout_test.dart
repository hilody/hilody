import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

class _StatefulSearchHeader extends StatefulWidget {
  const _StatefulSearchHeader();

  @override
  State<_StatefulSearchHeader> createState() => _StatefulSearchHeaderState();
}

class _StatefulSearchHeaderState extends State<_StatefulSearchHeader> {
  final TextEditingController controller = TextEditingController();
  final FocusNode focusNode = FocusNode();

  @override
  void dispose() {
    controller.dispose();
    focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const SizedBox(height: 48, child: Text('Pinned Header')),
      TextField(controller: controller, focusNode: focusNode),
    ],
  );
}

void main() {
  testWidgets(
    'F4-4 a large resize keeps the last mixed-height row at the bottom',
    (t) async {
      Future<void> resize(double height) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: height,
                child: KSheetPinnedLayout(
                  dataVersion: 1,
                  header: const SizedBox(height: 80),
                  pinnedBuilder: (_, controller) => ListView.builder(
                    controller: controller,
                    itemCount: 40,
                    itemBuilder: (_, i) => SizedBox(
                      height: i == 37 || i == 38 ? 140 : 48,
                      child: Text('row $i'),
                    ),
                  ),
                  unpinnedSliversBuilder: (_) => const [],
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await resize(560);
      await t.scrollUntilVisible(find.text('row 39'), 300);
      final position = t
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      position.jumpTo(position.maxScrollExtent);
      await t.pumpAndSettle();
      expect(find.text('row 39').hitTestable(), findsOneWidget);
      for (final height in [240.0, 560.0]) {
        await resize(height);
        expect(
          find.text('row 39').hitTestable(),
          findsOneWidget,
          reason: 'height $height',
        );
        expect(position.extentAfter, closeTo(0, .1));
        expect(t.getBottomLeft(find.text('row 39')).dy, closeTo(height, .1));
      }
    },
  );

  testWidgets(
    'F4-3 replacing equal-length data clears anchor across pin changes until scrolling',
    (t) async {
      Widget build(int version, double height) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: height,
            child: KSheetPinnedLayout(
              dataVersion: version,
              header: const SizedBox(height: 80),
              pinnedBuilder: (_, controller) => ListView.builder(
                controller: controller,
                itemExtent: 48,
                itemCount: 30,
                itemBuilder: (_, i) => Text('row $version $i'),
              ),
              unpinnedSliversBuilder: (_) => [
                SliverFixedExtentList.builder(
                  itemExtent: 48,
                  itemCount: 30,
                  itemBuilder: (_, i) => Text('row $version $i'),
                ),
              ],
            ),
          ),
        ),
      );
      ScrollPosition position() =>
          t.state<ScrollableState>(find.byType(Scrollable)).position;
      Future<void> pump(int version, double height) async {
        await t.pumpWidget(build(version, height));
        await t.pumpAndSettle();
      }

      await pump(1, 500);
      position().jumpTo(position().maxScrollExtent);
      await t.pumpAndSettle();
      await pump(2, 500);
      expect(position().pixels, closeTo(1020, .1));
      await pump(2, 150);
      expect(find.byType(CustomScrollView), findsOneWidget);
      // Keep the same centre row, accounting for the newly scrolling header.
      expect(position().pixels, closeTo(1020 + (420 - 150) / 2 + 80, .1));
      expect(find.text('row 2 29').hitTestable(), findsNothing);
      position().jumpTo(position().maxScrollExtent);
      await t.pumpAndSettle();
      await pump(2, 500);
      await pump(2, 150);
      expect(position().pixels, closeTo(1370, .1));
      expect(find.text('row 2 29').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'F3-11 replacing same-size data releases the bottom anchor without a remount',
    (tester) async {
      Widget build(int generation, double height) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: height,
            child: KSheetPinnedLayout(
              dataVersion: generation,
              header: const SizedBox(height: 80),
              pinnedBuilder: (_, controller) => ListView.builder(
                controller: controller,
                itemExtent: 48,
                itemCount: 30,
                itemBuilder: (_, i) => Text('row $generation $i'),
              ),
              unpinnedSliversBuilder: (_) => const [],
            ),
          ),
        ),
      );
      await tester.pumpWidget(build(30, 500));
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      final oldBottom = position.pixels;
      await tester.pumpWidget(build(40, 500));
      await tester.pumpAndSettle();
      expect(position.maxScrollExtent, oldBottom);
      await tester.pumpWidget(build(40, 300));
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(find.byType(Scrollable)).position,
        same(position),
      );
      expect(position.pixels, closeTo(oldBottom, .1));
      expect(find.text('row 40 29').hitTestable(), findsNothing);
    },
  );
  testWidgets(
    'F3-11 appending rows releases the bottom anchor without a remount',
    (tester) async {
      Widget build(int count, double height) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: height,
            child: KSheetPinnedLayout(
              header: const SizedBox(height: 80),
              pinnedBuilder: (_, controller) => ListView.builder(
                controller: controller,
                itemExtent: 48,
                itemCount: count,
                itemBuilder: (_, i) => Text('row $i'),
              ),
              unpinnedSliversBuilder: (_) => const [],
            ),
          ),
        ),
      );
      await tester.pumpWidget(build(30, 500));
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      final oldBottom = position.pixels;
      await tester.pumpWidget(build(40, 500));
      await tester.pumpAndSettle();
      expect(position.maxScrollExtent, greaterThan(oldBottom));
      await tester.pumpWidget(build(40, 300));
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(find.byType(Scrollable)).position,
        same(position),
      );
      expect(position.pixels, closeTo(oldBottom, .1));
      expect(find.text('row 39').hitTestable(), findsNothing);
    },
  );
  testWidgets(
    'pins header when tall and folds it into scroll view when short, keeping internal header text and focus',
    (tester) async {
      Widget build(double height) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: height,
            child: KSheetPinnedLayout(
              header: const _StatefulSearchHeader(),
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
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'typed query');
      await tester.pump();
      final headerStateBefore = tester.state<_StatefulSearchHeaderState>(
        find.byType(_StatefulSearchHeader),
      );
      expect(headerStateBefore.focusNode.hasFocus, isTrue);
      expect(headerStateBefore.controller.text, 'typed query');

      // Shrink below threshold while at top: header folds into the single
      // CustomScrollView while preserving its internal controller text and
      // focus (fails if GlobalKey is removed).
      await tester.pumpWidget(build(150));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(CustomScrollView), findsOneWidget);
      final headerStateShort = tester.state<_StatefulSearchHeaderState>(
        find.byType(_StatefulSearchHeader),
      );
      expect(identical(headerStateShort, headerStateBefore), isTrue);
      expect(headerStateShort.controller.text, 'typed query');
      expect(headerStateShort.focusNode.hasFocus, isTrue);

      // Expand back above threshold: internal text and focus survive.
      await tester.pumpWidget(build(500));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(CustomScrollView), findsNothing);
      expect(headerStateBefore.controller.text, 'typed query');
      expect(headerStateBefore.focusNode.hasFocus, isTrue);

      // Scroll deep while pinned, then shrink below threshold: header stays
      // mounted with its state and Row 25 stays visible.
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

      await tester.pumpWidget(build(150));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(headerStateBefore.mounted, isTrue);
      expect(headerStateBefore.controller.text, 'typed query');
      expect(headerStateBefore.focusNode.hasFocus, isTrue);
      expect(find.text('Row 25').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'K3: crossing pin threshold preserves scroll position in both directions and across multi-step shrink',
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

      // Multi-step shrink (simulating animated keyboard reopening): 500 -> 200
      // (still pinned above 184 threshold) -> 180 (unpinned). Bottom anchor
      // survives the intermediate pinned frame.
      await tester.pumpWidget(build(200));
      await tester.pump();
      expect(find.byType(CustomScrollView), findsNothing);

      await tester.pumpWidget(build(180));
      await tester.pump();
      expect(find.byType(CustomScrollView), findsOneWidget);
      expect(find.text('Row 29').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'P2: bottom anchor holds across viewport shrinks (180 -> 500 -> 200 -> 180 -> 110) until user scrolls away',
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

      // Scroll to bottom at 180 dp (unpinned).
      await tester.pumpWidget(build(180));
      await tester.scrollUntilVisible(
        find.text('Row 29'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Row 29'));
      await tester.pump();
      expect(find.text('Row 29').hitTestable(), findsOneWidget);

      // 180 -> 500 (pinned) -> 200 (still pinned) -> 180 (unpinned) -> 110 (still unpinned):
      // Row 29 must remain hit-testable at every step.
      for (final h in [500.0, 200.0, 180.0, 110.0]) {
        await tester.pumpWidget(build(h));
        await tester.pump();
        expect(
          find.text('Row 29').hitTestable(),
          findsOneWidget,
          reason: 'Row 29 should stay hit-testable at viewport height $h',
        );
      }

      // Scrolling away from the bottom releases the anchor: further shrinks do
      // not snap back to Row 29.
      await tester.pumpWidget(build(500));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Row 0'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(find.text('Row 0').hitTestable(), findsOneWidget);

      await tester.pumpWidget(build(200));
      await tester.pump();
      expect(find.text('Row 0').hitTestable(), findsOneWidget);
      expect(find.text('Row 29'), findsNothing);
    },
  );

  testWidgets(
    'remounted pinned list after a layout flip starts at top instead of reusing stale transfer offset',
    (tester) async {
      Widget build(double height, {required String mode}) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: height,
            child: KSheetPinnedLayout(
              header: const SizedBox(height: 100, child: Text('Pinned Header')),
              pinnedBuilder: (_, scrollController) {
                if (mode == 'empty') return const Center(child: Text('Empty'));
                return ListView.builder(
                  controller: scrollController,
                  itemCount: 30,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 48, child: Text('$mode $i')),
                );
              },
              unpinnedSliversBuilder: (_) {
                if (mode == 'empty') {
                  return const [
                    SliverToBoxAdapter(child: Center(child: Text('Empty'))),
                  ];
                }
                return [
                  SliverList.builder(
                    itemCount: 30,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 48, child: Text('$mode $i')),
                  ),
                ];
              },
            ),
          ),
        ),
      );

      // Start unpinned, scroll deep into Source A, then expand into pinned mode.
      await tester.pumpWidget(build(180, mode: 'A'));
      await tester.scrollUntilVisible(
        find.text('A 25'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('A 25'));
      await tester.pump();

      await tester.pumpWidget(build(500, mode: 'A'));
      await tester.pump();
      expect(find.byType(CustomScrollView), findsNothing);

      // Scroll back to the top while pinned, then switch to empty (unmounts
      // ListView) and then to Source B (remounts ListView with same controller).
      await tester.scrollUntilVisible(
        find.text('A 0'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(find.text('A 0').hitTestable(), findsOneWidget);

      await tester.pumpWidget(build(500, mode: 'empty'));
      await tester.pump();
      expect(find.text('Empty'), findsOneWidget);

      await tester.pumpWidget(build(500, mode: 'B'));
      await tester.pump();
      expect(find.text('B 0').hitTestable(), findsOneWidget);
      expect(find.text('B 25'), findsNothing);
    },
  );

  testWidgets(
    'P2: bottom anchor from list A resets when mounting fresh list B (A bottom -> empty -> B 500 -> shrink 180 keeps B 0)',
    (tester) async {
      Widget build(double height, {required String mode}) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: height,
            child: KSheetPinnedLayout(
              header: const SizedBox(height: 100, child: Text('Pinned Header')),
              pinnedBuilder: (_, scrollController) {
                if (mode == 'empty') return const Center(child: Text('Empty'));
                return ListView.builder(
                  controller: scrollController,
                  itemCount: 30,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 48, child: Text('$mode $i')),
                );
              },
              unpinnedSliversBuilder: (_) {
                if (mode == 'empty') {
                  return const [
                    SliverToBoxAdapter(child: Center(child: Text('Empty'))),
                  ];
                }
                return [
                  SliverList.builder(
                    itemCount: 30,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 48, child: Text('$mode $i')),
                  ),
                ];
              },
            ),
          ),
        ),
      );

      // Start pinned with A and scroll all the way to the bottom.
      await tester.pumpWidget(build(500, mode: 'A'));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('A 29'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('A 29'));
      await tester.pump();
      expect(find.text('A 29').hitTestable(), findsOneWidget);

      // Switch to empty/loading, then mount fresh list B at 500 dp without scrolling B.
      await tester.pumpWidget(build(500, mode: 'empty'));
      await tester.pump();
      expect(find.text('Empty'), findsOneWidget);

      await tester.pumpWidget(build(500, mode: 'B'));
      await tester.pump();
      expect(find.text('B 0').hitTestable(), findsOneWidget);

      // Shrink below threshold to 180 dp without scrolling B: B 0 stays visible.
      await tester.pumpWidget(build(180, mode: 'B'));
      await tester.pump();
      expect(find.byType(CustomScrollView), findsOneWidget);
      expect(find.text('B 0').hitTestable(), findsOneWidget);
      expect(find.text('B 29'), findsNothing);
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
