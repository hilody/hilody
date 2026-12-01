import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

/// A tall page: [far] sits below 30 filler rows.
Widget _page(KRevealController controller, {FocusNode? first}) => KRevealScope(
  controller: controller,
  child: KPage(
    buildAll: true,
    children: [
      for (var i = 0; i < 30; i++) SizedBox(height: 100, child: Text('row $i')),
      KRevealTarget(
        id: 'far',
        child: SetupSection(
          title: const Text('Far'),
          children: [TextField(focusNode: first, key: const ValueKey('field'))],
        ),
      ),
    ],
  ),
);

double _scrollOffset(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .pixels;

void main() {
  testWidgets('reveal scrolls a far target into view and pulses it', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final controller = KRevealController();
    await tester.pumpWidget(host(_page(controller)));
    expect(_scrollOffset(tester), 0);
    expect(controller.has('far'), isTrue);
    final done = controller.reveal('far');
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(await done, isTrue);
    expect(_scrollOffset(tester), greaterThan(0));
    expect(find.text('Far').hitTestable(), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('pulse state is playing right after the scroll', (tester) async {
    useWindow(tester, const Size(400, 800));
    final controller = KRevealController();
    await tester.pumpWidget(host(_page(controller)));
    final future = controller.reveal('far');
    // Scroll finished, pulse not yet over.
    await tester.pump();
    await tester.pump(KMotion.slow + const Duration(milliseconds: 50));
    await future;
    final pulse = tester.state<SetupSectionPulseState>(
      find.byType(SetupSectionPulse),
    );
    expect(pulse.isPulsing, isTrue);
    await tester.pumpAndSettle();
    expect(pulse.isPulsing, isFalse);
  });

  testWidgets('an unknown id returns false and moves nothing', (tester) async {
    useWindow(tester, const Size(400, 800));
    final controller = KRevealController();
    await tester.pumpWidget(host(_page(controller)));
    expect(await controller.reveal('nope'), isFalse);
    expect(_scrollOffset(tester), 0);
  });

  testWidgets('reduced motion jumps and does not pulse', (tester) async {
    useWindow(tester, const Size(400, 800));
    final controller = KRevealController();
    await tester.pumpWidget(host(_page(controller), reduceMotion: true));
    final done = controller.reveal('far');
    await tester.pump();
    expect(await done, isTrue);
    expect(_scrollOffset(tester), greaterThan(0));
    final pulse = tester.state<SetupSectionPulseState>(
      find.byType(SetupSectionPulse),
    );
    expect(pulse.isPulsing, isFalse);
  });

  testWidgets('desktop: the first control of the target gets the focus', (
    tester,
  ) async {
    useWindow(tester, const Size(1400, 900));
    final controller = KRevealController();
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(host(_page(controller, first: node)));
    final done = controller.reveal('far');
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    await done;
    expect(node.hasFocus, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('mobile: the focus stays where it was', (tester) async {
    useWindow(tester, const Size(400, 800));
    final controller = KRevealController();
    final node = FocusNode();
    addTearDown(node.dispose);
    await tester.pumpWidget(host(_page(controller, first: node)));
    final done = controller.reveal('far');
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    await done;
    expect(node.hasFocus, isFalse);
    await tester.pumpAndSettle();
  });

  testWidgets('a target leaving the tree is forgotten', (tester) async {
    useWindow(tester, const Size(400, 800));
    final controller = KRevealController();
    await tester.pumpWidget(host(_page(controller)));
    await tester.pumpWidget(
      host(
        KRevealScope(controller: controller, child: const SizedBox.shrink()),
      ),
    );
    expect(controller.has('far'), isFalse);
    expect(await controller.reveal('far'), isFalse);
  });

  testWidgets('a target without a scope just renders', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(const KRevealTarget(id: 'x', child: Text('alone'))),
    );
    expect(find.text('alone'), findsOneWidget);
    expect(KRevealScope.maybeOf(tester.element(find.text('alone'))), isNull);
  });
}
